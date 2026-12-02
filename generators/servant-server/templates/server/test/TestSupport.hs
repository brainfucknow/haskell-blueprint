-- | Shared setup of the integration specs.
--
-- The suite needs a reachable PostgreSQL (@DATABASE_URL@). It creates a
-- schema of its own, runs the migrations in it and drops it afterwards, so it
-- never touches application data.
module TestSupport
  ( TestContext (..)
  , adminToken
  , arrayOf
  , asJson
  , bodyOf
  , createdId
  , encodePath
  , entityPath
  , get'
  , hasFieldError
  , headerOf
  , idOf
  , messageOf
  , nextUnique
  , overriding
  , readInt
  , send
  , sendMergePatch
  , shouldContainPairs
  , showId
  , tokenFor
  , userToken
  , withTestContext
  ) where

import App.Api (api, server)
import App.Info (appName)
import Control.Exception (bracket)
import Data.Aeson (Value (..), decode, encode, object, (.=))
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap qualified as KeyMap
import Data.Aeson.Types (Pair)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.CaseInsensitive qualified as CI
import Data.Foldable (toList)
import Data.IORef (IORef, atomicModifyIORef', newIORef)
import Data.Int (Int64)
import Data.Maybe (fromMaybe)
import Data.Pool (destroyAllResources)
import Data.Scientific (toBoundedInteger)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Time.Clock.POSIX (getPOSIXTime)
import Database.Persist.Sql (rawExecute, runSqlPool)
import JHipster.Config (Config (..))
import JHipster.Env (Env (..))
import JHipster.Migration (runMigrations)
import JHipster.Server (application, newEnv)
import Network.HTTP.Types (Method, hAuthorization, hContentType, methodGet, methodPatch, methodPost)
import Network.Wai (Application)
import Network.Wai.Test (SResponse (..))
import System.Environment (lookupEnv)
import System.FilePath ((</>))
import Test.Hspec (Expectation, expectationFailure)
import Test.Hspec.Wai (WaiSession, request)
import Text.Read (readMaybe)

data TestContext = TestContext
  { env :: Env
  , app :: Application
  , counter :: IORef Int
  }

-- | A number no other call got, for values that have to be unique.
nextUnique :: TestContext -> IO Int
nextUnique ctx = atomicModifyIORef' ctx.counter (\current -> (current + 1, current + 1))

testConfig :: Text -> Config
testConfig databaseUrl =
  Config
    { port = 0
    , databaseUrl
    , databasePoolSize = 4
    , jwtSecret = BS.replicate 64 120
    , jwtValiditySeconds = 3600
    , jwtValidityRememberMeSeconds = 7200
    , staticDir = "static"
    , migrationsDir = "migrations"
    , profiles = ["test"]
    , mailFrom = "test@localhost"
    , mailBaseUrl = "http://localhost"
    , initialAdminPassword = Nothing
    }

-- | libpq accepts a URI or a keyword string. Both get the search path added.
withSearchPath :: Text -> Text -> Text
withSearchPath schema url
  | "postgres" `T.isPrefixOf` url && "://" `T.isInfixOf` url =
      url <> (if T.any (== '?') url then "&" else "?") <> "options=-csearch_path%3D" <> schema
  | otherwise = url <> " options=-csearch_path=" <> schema

withTestContext :: (TestContext -> IO a) -> IO a
withTestContext action = do
  baseUrl <- maybe ("postgresql://" <> appName <> "@localhost:5432/" <> appName) T.pack <$> lookupEnv "DATABASE_URL"
  stamp <- round . (* 1000000) <$> getPOSIXTime :: IO Integer
  let schema = "test_" <> T.pack (show stamp)
      quiet _ = pure ()
  bracket (newEnv (testConfig baseUrl) quiet) (destroyAllResources . (.pool)) $ \admin ->
    bracket
      (runSqlPool (rawExecute ("CREATE SCHEMA " <> schema) []) admin.pool)
      (\_ -> runSqlPool (rawExecute ("SET client_min_messages = warning; DROP SCHEMA " <> schema <> " CASCADE") []) admin.pool)
      $ \_ ->
        bracket (newEnv (testConfig (withSearchPath schema baseUrl)) quiet) (destroyAllResources . (.pool)) $ \env -> do
          runMigrations env.config.migrationsDir env.pool quiet
          runMigrations (env.config.migrationsDir </> "dev") env.pool quiet
          counter <- newIORef 0
          action TestContext{env, app = application api env server, counter}

-- | A request with an optional bearer token and an optional JSON body.
send :: Method -> ByteString -> Maybe Text -> Maybe Value -> WaiSession st SResponse
send method path token body =
  request
    method
    path
    ([(hAuthorization, "Bearer " <> TE.encodeUtf8 t) | t <- toList token] <> [(hContentType, "application/json") | _ <- toList body])
    (maybe "" encode body)

get' :: ByteString -> Maybe Text -> WaiSession st SResponse
get' path token = send methodGet path token Nothing

tokenFor :: Text -> Text -> WaiSession st Text
tokenFor username password = do
  response <- send methodPost "/api/authenticate" Nothing (Just (object ["username" .= username, "password" .= password]))
  pure $ case asJson response of
    Just (Object o) | Just (String token) <- KeyMap.lookup "id_token" o -> token
    _ -> ""

adminToken, userToken :: WaiSession st Text
adminToken = tokenFor "admin" "admin"
userToken = tokenFor "user" "user"

asJson :: SResponse -> Maybe Value
asJson = decode . simpleBody

bodyOf :: SResponse -> Value
bodyOf = fromMaybe Null . asJson

headerOf :: Text -> SResponse -> Maybe Text
headerOf name response =
  lookup (CI.mk name) [(CI.map TE.decodeUtf8Lenient header, TE.decodeUtf8Lenient value) | (header, value) <- simpleHeaders response]

field :: Text -> Value -> Maybe Value
field name = \case
  Object o -> KeyMap.lookup (Key.fromText name) o
  _ -> Nothing

idOf :: Value -> Maybe Int64
idOf value = case field "id" value of
  Just (Number number) -> toBoundedInteger number
  _ -> Nothing

-- | The id of the entity a 201 response carries, or -1.
createdId :: SResponse -> Int64
createdId = fromMaybe (-1) . idOf . bodyOf

-- | The i18n key of a problem response.
messageOf :: SResponse -> Maybe Text
messageOf response = case field "message" (bodyOf response) of
  Just (String key) -> Just key
  _ -> Nothing

hasFieldError :: Text -> SResponse -> Bool
hasFieldError name response = case field "fieldErrors" (bodyOf response) of
  Just (Array errors) -> any ((== Just (String name)) . field "field") errors
  _ -> False

encodePath :: Text -> ByteString
encodePath = TE.encodeUtf8

showId :: Int64 -> Text
showId = T.pack . show

-- | @entityPath "/api/departments" 7@ is @/api/departments/7@.
entityPath :: Text -> Int64 -> ByteString
entityPath path key = encodePath (path <> "/" <> showId key)

readInt :: Text -> Maybe Int
readInt = readMaybe . T.unpack

-- | What the JHipster clients send on a partial update.
sendMergePatch :: ByteString -> Text -> Value -> WaiSession st SResponse
sendMergePatch path token body =
  request
    methodPatch
    path
    [(hAuthorization, "Bearer " <> TE.encodeUtf8 token), (hContentType, "application/merge-patch+json")]
    (encode body)

-- | The elements of a JSON array response, or nothing.
arrayOf :: SResponse -> [Value]
arrayOf response = case bodyOf response of
  Array items -> toList items
  _ -> []

-- | The first list wins where both have a key.
overriding :: [Pair] -> [Pair] -> [Pair]
overriding replacements original = replacements <> filter ((`notElem` map fst replacements) . fst) original

-- | Every expected pair is in the response body. Expected objects only need
-- to be contained in the actual ones, so a relationship sent as an id matches
-- the nested object that comes back.
shouldContainPairs :: SResponse -> [Pair] -> Expectation
shouldContainPairs response expected = case bodyOf response of
  Object actual -> case [name | (name, value) <- expected, not (maybe False (value `containedIn`) (KeyMap.lookup name actual))] of
    [] -> pure ()
    missing -> expectationFailure ("response differs in " <> show missing <> ": " <> show (Object actual))
  other -> expectationFailure ("expected a JSON object, got " <> show other)
 where
  containedIn (Object wanted) (Object got) = and [maybe False (value `containedIn`) (KeyMap.lookup name got) | (name, value) <- KeyMap.toList wanted]
  containedIn wanted got = wanted == got
