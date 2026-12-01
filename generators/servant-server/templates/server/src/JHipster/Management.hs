-- | The management endpoints the JHipster clients call.
module JHipster.Management
  ( ManagementApi
  , managementServer
  ) where

import App.Info (appName, appVersion)
import Control.Monad.Reader (asks)
import Data.Aeson (Value, object, (.=))
import Data.Aeson qualified as Aeson
import Data.Text (Text)
import Database.Persist.Sql (Single (..), rawSql)
import JHipster.Auth (AuthUser, Protected, isAdmin)
import JHipster.Config (Config (..))
import JHipster.Env (AppM, Env (..), runDb)
import Network.HTTP.Types (hContentType)
import Servant (Get, JSON, ServerT, err503, errBody, errHeaders, (:<|>) (..), (:>))
import Servant.Auth.Server (AuthResult (..))
import UnliftIO.Exception (throwIO, tryAny)

type ManagementApi =
  "health" :> Protected :> Get '[JSON] Value
    :<|> "health" :> "liveness" :> Get '[JSON] Value
    :<|> "health" :> "readiness" :> Get '[JSON] Value
    :<|> "info" :> Get '[JSON] Value

managementServer :: ServerT ManagementApi AppM
managementServer = health :<|> pure up :<|> readiness :<|> info

up :: Value
up = object ["status" .= ("UP" :: Text)]

databaseIsUp :: AppM Bool
databaseIsUp = either (const False) (const True) <$> tryAny (runDb (rawSql "SELECT 1" [] :: _ [Single Int]))

-- | Anonymous callers get the status only, administrators the components.
health :: AuthResult AuthUser -> AppM Value
health auth = do
  dbUp <- databaseIsUp
  let status = if dbUp then "UP" else "DOWN" :: Text
      components =
        object
          [ "db" .= object ["status" .= status, "details" .= object ["database" .= ("PostgreSQL" :: Text)]]
          , "livenessState" .= up
          , "ping" .= up
          , "readinessState" .= object ["status" .= status]
          ]
      showDetails = case auth of
        Authenticated user -> isAdmin user
        _ -> False
      body =
        object $
          ["status" .= status, "groups" .= (["liveness", "readiness"] :: [Text])]
            <> ["components" .= components | showDetails]
  if dbUp then pure body else unavailable body

readiness :: AppM Value
readiness = do
  dbUp <- databaseIsUp
  if dbUp then pure up else unavailable (object ["status" .= ("DOWN" :: Text)])

unavailable :: Value -> AppM a
unavailable body = throwIO err503{errBody = Aeson.encode body, errHeaders = [(hContentType, "application/json")]}

info :: AppM Value
info = do
  profiles <- asks (.config.profiles)
  pure $
    object
      [ "activeProfiles" .= profiles
      , "display-ribbon-on-profiles" .= ("dev" :: Text)
      , "build" .= object ["artifact" .= appName, "name" .= appName, "version" .= appVersion]
      , "git" .= object []
      ]
