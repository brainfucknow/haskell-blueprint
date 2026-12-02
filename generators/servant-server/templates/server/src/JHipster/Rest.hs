-- | Shared behaviour of entity resources: id checks, alert headers,
-- validation and the JSON merge patch content type.
module JHipster.Rest
  ( Alerted
  , Created
  , MergePatchJSON
  , Resource (..)
  , alerted
  , createEntity
  , deleteEntity
  , getEntity
  , mapResource
  , patchEntity
  , updateEntity
  ) where

import App.Info (AlertHeader, ParamsHeader)
import Control.Monad (when)
import Data.Aeson (FromJSON, eitherDecode)
import Data.Int (Int64)
import Data.List.NonEmpty (NonEmpty (..))
import Data.Maybe (isJust)
import Data.Text (Text)
import Data.Text qualified as T
import JHipster.Env (AppM, DB, failWith, orFail, runDb)
import JHipster.Error (badRequestAlert, internalError, notFound)
import JHipster.Validation (Validation, runValidation)
import Network.HTTP.Media ((//))
import Servant (Accept (..), Header, Headers, MimeUnrender (..), NoContent (..), addHeader)

type Alerted a = Headers '[Header AlertHeader Text, Header ParamsHeader Text] a

type Created a = Headers '[Header "Location" Text, Header AlertHeader Text, Header ParamsHeader Text] a

-- | @application/merge-patch+json@, what the JHipster clients send on PATCH.
data MergePatchJSON

instance Accept MergePatchJSON where
  contentTypes _ = ("application" // "merge-patch+json") :| []

instance (FromJSON a) => MimeUnrender MergePatchJSON a where
  mimeUnrender _ = eitherDecode

alerted :: Text -> Text -> a -> Alerted a
alerted key param = addHeader key . addHeader param

-- | Everything the shared handlers need to know about one entity.
data Resource json = Resource
  { name :: Text
  -- ^ @department@, the @params@ of error responses
  , alertKey :: Text
  -- ^ @refappApp.department@
  , path :: Text
  -- ^ @/api/departments@
  , getId :: json -> Maybe Int64
  , find :: Int64 -> DB (Maybe json)
  , create :: json -> Validation (DB Int64)
  , replace :: Int64 -> json -> Validation (DB ())
  , merge :: json -> json -> json
  -- ^ existing value, then the patch
  , remove :: Int64 -> DB ()
  }

-- | Exposes a resource through another JSON type, as the DTO option does.
mapResource :: (json -> dto) -> (dto -> json) -> Resource json -> Resource dto
mapResource toDto fromDto resource =
  Resource
    { name = resource.name
    , alertKey = resource.alertKey
    , path = resource.path
    , getId = resource.getId . fromDto
    , find = fmap (fmap toDto) . resource.find
    , create = resource.create . fromDto
    , replace = \key -> resource.replace key . fromDto
    , merge = \existing patch -> toDto (resource.merge (fromDto existing) (fromDto patch))
    , remove = resource.remove
    }

validated :: Resource json -> Validation a -> AppM a
validated resource = either failWith pure . runValidation resource.name

showId :: Int64 -> Text
showId = T.pack . show

createEntity :: Resource json -> json -> AppM (Created json)
createEntity resource body = do
  insert <- validated resource (resource.create body)
  when (isJust (resource.getId body)) $
    failWith (badRequestAlert resource.name "idexists" "A new entity cannot already have an ID")
  (key, saved) <- runDb $ do
    key <- insert
    (,) key <$> resource.find key
  entity <- orFail internalError saved
  pure (addHeader (resource.path <> "/" <> showId key) (alerted (resource.alertKey <> ".created") (showId key) entity))

checkId :: Resource json -> Int64 -> json -> AppM ()
checkId resource key body = do
  bodyId <- orFail (badRequestAlert resource.name "idnull" "Invalid id") (resource.getId body)
  when (bodyId /= key) $ failWith (badRequestAlert resource.name "idinvalid" "Invalid ID")

idNotFound :: Resource json -> AppM a
idNotFound resource = failWith (badRequestAlert resource.name "idnotfound" "Entity not found")

updateEntity :: Resource json -> Int64 -> json -> AppM (Alerted json)
updateEntity resource key body = do
  replace <- validated resource (resource.replace key body)
  checkId resource key body
  saved <- runDb $ do
    existing <- resource.find key
    case existing of
      Nothing -> pure Nothing
      Just _ -> replace *> resource.find key
  maybe (idNotFound resource) (pure . alerted (resource.alertKey <> ".updated") (showId key)) saved

-- | Properties that are absent or @null@ in the patch keep their value.
patchEntity :: Resource json -> Int64 -> json -> AppM (Alerted json)
patchEntity resource key patch = do
  checkId resource key patch
  existing <- runDb (resource.find key) >>= maybe (idNotFound resource) pure
  replace <- validated resource (resource.replace key (resource.merge existing patch))
  saved <- runDb (replace *> resource.find key)
  maybe (idNotFound resource) (pure . alerted (resource.alertKey <> ".updated") (showId key)) saved

getEntity :: Resource json -> Int64 -> AppM json
getEntity resource key = runDb (resource.find key) >>= orFail notFound

deleteEntity :: Resource json -> Int64 -> AppM (Alerted NoContent)
deleteEntity resource key = do
  runDb (resource.remove key)
  pure (alerted (resource.alertKey <> ".deleted") (showId key) NoContent)
