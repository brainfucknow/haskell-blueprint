-- | Applies the versioned SQL files listed in @migrations/index.txt@.
--
-- Files run in index order, once, inside a single transaction guarded by an
-- advisory lock. Applied files are recorded with a checksum in
-- @schema_migrations@; an applied file that changed afterwards stops startup.
module JHipster.Migration
  ( MigrationError (..)
  , indexEntries
  , runMigrations
  ) where

import Control.Exception (Exception, throwIO)
import Control.Monad (forM_, unless, when)
import Control.Monad.IO.Class (liftIO)
import Crypto.Hash (Digest, SHA256, hash)
import Data.ByteString qualified as BS
import Data.Map.Strict qualified as Map
import Data.Pool (Pool)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Database.Persist.Sql (PersistValue (PersistText), Single (..), SqlBackend, rawExecute, rawSql, runSqlPool)
import System.Directory (doesFileExist)
import System.FilePath ((</>))

data MigrationError
  = MissingIndex FilePath
  | MissingFile FilePath
  | ChangedAfterApply Text
  deriving (Eq, Show)

instance Exception MigrationError

-- | File names from an index: one per line, @#@ starts a comment.
indexEntries :: Text -> [Text]
indexEntries = filter (\line -> not (T.null line) && not ("#" `T.isPrefixOf` line)) . map T.strip . T.lines

runMigrations :: FilePath -> Pool SqlBackend -> (Text -> IO ()) -> IO ()
runMigrations directory pool logger = do
  let indexFile = directory </> "index.txt"
  indexExists <- doesFileExist indexFile
  unless indexExists (throwIO (MissingIndex indexFile))
  names <- indexEntries <$> TIO.readFile indexFile
  files <- mapM load names
  flip runSqlPool pool $ do
    rawExecute "DO $$ BEGIN PERFORM pg_advisory_xact_lock(7153406); END $$" []
    rawExecute
      "CREATE TABLE IF NOT EXISTS schema_migrations (name text PRIMARY KEY, checksum text NOT NULL, applied_at timestamptz NOT NULL DEFAULT now())"
      []
    applied <- Map.fromList . map (\(Single name, Single checksum) -> (name, checksum)) <$> rawSql "SELECT name, checksum FROM schema_migrations" []
    forM_ files $ \(name, checksum, sql) -> case Map.lookup name applied of
      Just recorded -> when (recorded /= checksum) (liftIO (throwIO (ChangedAfterApply name)))
      Nothing -> do
        liftIO (logger ("Applying migration " <> name))
        -- Persistent reads a single question mark as a parameter placeholder.
        rawExecute (T.replace "?" "??" sql) []
        rawExecute "INSERT INTO schema_migrations (name, checksum) VALUES (?, ?)" [PersistText name, PersistText checksum]
 where
  load name = do
    let file = directory </> T.unpack name
    exists <- doesFileExist file
    unless exists (throwIO (MissingFile file))
    raw <- BS.readFile file
    pure (name, T.pack (show (hash raw :: Digest SHA256)), TE.decodeUtf8Lenient raw)
