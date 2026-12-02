module Main (main) where

import App.Api (api, server)
import Control.Exception (throwIO)
import Control.Monad (unless, when)
import Data.Text qualified as T
import Data.Time (getCurrentTime)
import Database.Persist.Sql (runSqlPool)
import JHipster.Config (Config (..), ConfigError (..), isDevelopment, loadConfig)
import JHipster.Env (Env (..))
import JHipster.Migration (runMigrations)
import JHipster.Server (application, newEnv, stdoutLogger)
import JHipster.User.Repository (hashPassword, provisionAdmin)
import JHipster.User.Types (validPassword)
import Network.Wai.Handler.Warp qualified as Warp
import System.FilePath ((</>))

main :: IO ()
main = do
  config <- loadConfig
  env <- newEnv config stdoutLogger
  runMigrations config.migrationsDir env.pool env.logger
  -- The accounts admin/admin and user/user only exist with the dev profile.
  when (isDevelopment config) $
    runMigrations (config.migrationsDir </> "dev") env.pool env.logger
  createInitialAdmin env
  env.logger ("Listening on port " <> T.pack (show config.port))
  Warp.run config.port (application api env server)

-- | Outside development nobody can log in until an administrator exists.
-- @INITIAL_ADMIN_PASSWORD@ creates one, once.
createInitialAdmin :: Env -> IO ()
createInitialAdmin env = case env.config.initialAdminPassword of
  Nothing -> pure ()
  Just password -> do
    unless (validPassword password && T.length password >= 8) $
      throwIO (ConfigError ["INITIAL_ADMIN_PASSWORD must have 8 to 100 characters, at most 72 bytes"])
    hashed <- hashPassword password >>= maybe (throwIO (ConfigError ["INITIAL_ADMIN_PASSWORD could not be hashed"])) pure
    now <- getCurrentTime
    created <- runSqlPool (provisionAdmin hashed now) env.pool
    when created (env.logger "Created the administrator account admin from INITIAL_ADMIN_PASSWORD")
