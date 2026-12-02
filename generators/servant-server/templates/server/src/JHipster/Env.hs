-- | The application environment and the monad handlers run in.
module JHipster.Env
  ( AppM (..)
  , DB
  , Env (..)
  , RequestInfo (..)
  , Logger
  , emptyRequestInfo
  , failWith
  , logInfo
  , orFail
  , runAppM
  , runDb
  ) where

import Control.Monad.Catch (MonadCatch, MonadThrow)
import Control.Monad.IO.Class (MonadIO (..))
import Control.Monad.IO.Unlift (MonadUnliftIO)
import Control.Monad.Reader (MonadReader, ReaderT (..), asks)
import Data.Pool (Pool)
import Data.Text (Text)
import Database.Persist.Sql (SqlBackend, runSqlPool)
import JHipster.Config (Config)
import JHipster.Error (AppError)
import Servant.Auth.Server (JWTSettings)
import UnliftIO.Exception (throwIO)

type Logger = Text -> IO ()

-- | What handlers need to know about the request they serve.
data RequestInfo = RequestInfo
  { path :: Text
  -- ^ @/api/departments@
  , baseUrl :: Text
  -- ^ @http://localhost:8080@
  , query :: [(Text, Maybe Text)]
  }

emptyRequestInfo :: RequestInfo
emptyRequestInfo = RequestInfo{path = "", baseUrl = "", query = []}

data Env = Env
  { config :: Config
  , pool :: Pool SqlBackend
  , jwtSettings :: JWTSettings
  , logger :: Logger
  , request :: RequestInfo
  }

newtype AppM a = AppM (ReaderT Env IO a)
  deriving newtype (Functor, Applicative, Monad, MonadIO, MonadReader Env, MonadUnliftIO, MonadThrow, MonadCatch)

-- | A database action. 'runDb' wraps it in one transaction.
type DB = ReaderT SqlBackend IO

runAppM :: Env -> AppM a -> IO a
runAppM env (AppM action) = runReaderT action env

runDb :: DB a -> AppM a
runDb action = do
  pool <- asks (.pool)
  liftIO (runSqlPool action pool)

logInfo :: Text -> AppM ()
logInfo line = do
  logger <- asks (.logger)
  liftIO (logger line)

failWith :: AppError -> AppM a
failWith = throwIO

orFail :: AppError -> Maybe a -> AppM a
orFail e = maybe (failWith e) pure
