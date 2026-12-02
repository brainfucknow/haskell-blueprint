-- | Application configuration, read once at startup from environment variables.
module JHipster.Config
  ( Config (..)
  , ConfigError (..)
  , isDevelopment
  , loadConfig
  , parseConfig
  ) where

import Control.Exception (Exception, throwIO)
import Control.Monad (unless, void)
import Data.Bifunctor (bimap)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Base64 qualified as Base64
import Data.Either (lefts)
import Data.Int (Int64)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, mapMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import System.Directory (doesFileExist)
import System.Environment (getEnvironment)
import Text.Read (readMaybe)

data Config = Config
  { port :: Int
  -- ^ @PORT@
  , databaseUrl :: Text
  -- ^ @DATABASE_URL@, a libpq connection string or URI
  , databasePoolSize :: Int
  -- ^ @DATABASE_POOL_SIZE@
  , jwtSecret :: ByteString
  -- ^ @JWT_BASE64_SECRET@, decoded. At least 64 bytes for HS512
  , jwtValiditySeconds :: Int64
  -- ^ @JWT_TOKEN_VALIDITY_SECONDS@
  , jwtValidityRememberMeSeconds :: Int64
  -- ^ @JWT_TOKEN_VALIDITY_SECONDS_REMEMBER_ME@
  , staticDir :: FilePath
  -- ^ @STATIC_DIR@, the built client
  , migrationsDir :: FilePath
  -- ^ @MIGRATIONS_DIR@
  , profiles :: [Text]
  -- ^ @APP_PROFILES@, comma separated, reported by @/management/info@
  , mailFrom :: Text
  -- ^ @MAIL_FROM@
  , mailBaseUrl :: Text
  -- ^ @MAIL_BASE_URL@, used in links of activation and reset mails
  , initialAdminPassword :: Maybe Text
  -- ^ @INITIAL_ADMIN_PASSWORD@, creates the user @admin@ when no administrator exists
  }
  deriving (Eq, Show)

-- | With the @dev@ or @test@ profile the default accounts exist and account
-- mails are written to the log.
isDevelopment :: Config -> Bool
isDevelopment config = any (`elem` config.profiles) ["dev", "test"]

newtype ConfigError = ConfigError [Text]
  deriving (Eq, Show)

instance Exception ConfigError

-- | Reads @.env@ from the working directory when present, then the process
-- environment. Process variables win over @.env@.
loadConfig :: IO Config
loadConfig = do
  dotEnvExists <- doesFileExist ".env"
  fileVars <- if dotEnvExists then parseDotEnv <$> TIO.readFile ".env" else pure Map.empty
  processVars <- Map.fromList . map (bimap T.pack T.pack) <$> getEnvironment
  either (throwIO . ConfigError) pure (parseConfig (Map.union processVars fileVars))

parseDotEnv :: Text -> Map Text Text
parseDotEnv = Map.fromList . mapMaybe parseLine . T.lines
 where
  parseLine raw =
    let line = T.strip raw
        (key, rest) = T.breakOn "=" line
     in if T.null line || "#" `T.isPrefixOf` line || T.null rest
          then Nothing
          else Just (T.strip key, unquote (T.strip (T.drop 1 rest)))
  unquote value =
    fromMaybe value (T.stripPrefix "\"" value >>= T.stripSuffix "\"")

-- | Every problem is reported, not only the first one.
parseConfig :: Map Text Text -> Either [Text] Config
parseConfig vars = do
  let port = optional "PORT" 8080 readInt
      databaseUrl = required "DATABASE_URL" Right
      databasePoolSize = optional "DATABASE_POOL_SIZE" 10 readInt
      jwtSecret = required "JWT_BASE64_SECRET" readSecret
      jwtValiditySeconds = optional "JWT_TOKEN_VALIDITY_SECONDS" 86400 readInt
      jwtValidityRememberMeSeconds = optional "JWT_TOKEN_VALIDITY_SECONDS_REMEMBER_ME" 2592000 readInt
      staticDir = optional "STATIC_DIR" "static" (Right . T.unpack)
      migrationsDir = optional "MIGRATIONS_DIR" "migrations" (Right . T.unpack)
      profiles = optional "APP_PROFILES" ["dev"] (Right . filter (not . T.null) . map T.strip . T.splitOn ",")
      mailFrom = optional "MAIL_FROM" "noreply@localhost" Right
      mailBaseUrl = optional "MAIL_BASE_URL" "http://127.0.0.1:8080" Right
      initialAdminPassword = optional "INITIAL_ADMIN_PASSWORD" Nothing (Right . Just)
      problems =
        lefts [void port, void databaseUrl, void databasePoolSize, void jwtSecret, void jwtValiditySeconds]
          <> lefts [void jwtValidityRememberMeSeconds, void staticDir, void migrationsDir, void profiles]
          <> lefts [void mailFrom, void mailBaseUrl, void initialAdminPassword]
  unless (null problems) (Left problems)
  first pure $
    Config
      <$> port
      <*> databaseUrl
      <*> databasePoolSize
      <*> jwtSecret
      <*> jwtValiditySeconds
      <*> jwtValidityRememberMeSeconds
      <*> staticDir
      <*> migrationsDir
      <*> profiles
      <*> mailFrom
      <*> mailBaseUrl
      <*> initialAdminPassword
 where
  first f = either (Left . f) Right
  lookupVar name = case Map.lookup name vars of
    Just value | not (T.null (T.strip value)) -> Just (T.strip value)
    _ -> Nothing
  required name parse = case lookupVar name of
    Nothing -> Left (name <> " is not set")
    Just value -> first (\problem -> name <> " " <> problem) (parse value)
  optional name fallback parse = case lookupVar name of
    Nothing -> Right fallback
    Just value -> first (\problem -> name <> " " <> problem) (parse value)
  readInt :: (Read a, Ord a, Num a) => Text -> Either Text a
  readInt value = case readMaybe (T.unpack value) of
    Just number | number > 0 -> Right number
    _ -> Left "must be a positive integer"
  readSecret value = case Base64.decode (TE.encodeUtf8 value) of
    Right secret | BS.length secret >= 64 -> Right secret
    Right _ -> Left "must decode to at least 64 bytes"
    Left _ -> Left "must be base64"
