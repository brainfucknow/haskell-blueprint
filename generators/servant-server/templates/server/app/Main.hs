module Main (main) where

import App.Api (api, server)
import Data.Text qualified as T
import JHipster.Config (Config (..), loadConfig)
import JHipster.Env (Env (..))
import JHipster.Migration (runMigrations)
import JHipster.Server (application, newEnv, stdoutLogger)
import Network.Wai.Handler.Warp qualified as Warp

main :: IO ()
main = do
  config <- loadConfig
  env <- newEnv config stdoutLogger
  runMigrations config.migrationsDir env.pool env.logger
  env.logger ("Listening on port " <> T.pack (show config.port))
  Warp.run config.port (application api env server)
