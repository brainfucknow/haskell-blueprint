-- | The API of the application as one Servant type.
module App.Api
  ( Api
  , EntityApi
  , api
  , server
  ) where

import JHipster.Account (AccountApi, accountServer)
import JHipster.Env (AppM)
import JHipster.Management (ManagementApi, managementServer)
import JHipster.UserManagement (UserApi, userServer)
import Servant

-- jhipster-needle-api-add-import - JHipster will add entity imports here

type Api =
  "management" :> ManagementApi
    :<|> "api" :> AccountApi
    :<|> "api" :> UserApi
    :<|> "api" :> EntityApi

-- | One line per entity, each defined in its own module.
type EntityApi =
  EmptyAPI

-- jhipster-needle-api-add-type - JHipster will add entity API types here

api :: Proxy Api
api = Proxy

server :: ServerT Api AppM
server =
  managementServer
    :<|> accountServer
    :<|> userServer
    :<|> entityServer

entityServer :: ServerT EntityApi AppM
entityServer =
  emptyServer

-- jhipster-needle-api-add-server - JHipster will add entity servers here
