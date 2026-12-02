module JHipster.MigrationSpec (spec) where

import Control.Exception (SomeException, try)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Database.Persist.Sql (Single (..), rawSql, runSqlPool)
import JHipster.Config (Config (..))
import JHipster.Env (Env (..))
import JHipster.Migration
import System.Directory (createDirectoryIfMissing, getTemporaryDirectory, removePathForcibly)
import System.FilePath ((</>))
import Test.Hspec
import TestSupport (TestContext (..))

appliedNames :: TestContext -> IO [Text]
appliedNames ctx =
  map unSingle <$> runSqlPool (rawSql "SELECT name FROM schema_migrations ORDER BY applied_at, name" []) ctx.env.pool

writeMigrations :: FilePath -> [(Text, Text)] -> IO ()
writeMigrations directory files = do
  createDirectoryIfMissing True directory
  TIO.writeFile (directory </> "index.txt") (T.unlines ("# test index" : map fst files))
  mapM_ (\(name, sql) -> TIO.writeFile (directory </> T.unpack name) sql) files

spec :: TestContext -> Spec
spec ctx = describe "JHipster.Migration" $ do
  it "ignores comments and blank lines in the index" $
    indexEntries "# comment\n\na.sql\n  b.sql  \n" `shouldBe` ["a.sql", "b.sql"]

  it "has applied every file of the index" $ do
    index <- indexEntries <$> TIO.readFile (ctx.env.config.migrationsDir </> "index.txt")
    development <- indexEntries <$> TIO.readFile (ctx.env.config.migrationsDir </> "dev" </> "index.txt")
    applied <- appliedNames ctx
    filter (not . ("spec_" `T.isPrefixOf`)) applied `shouldMatchList` (index <> development)

  it "keeps the default accounts out of the migrations every deployment runs" $ do
    index <- indexEntries <$> TIO.readFile (ctx.env.config.migrationsDir </> "index.txt")
    contents <- mapM (TIO.readFile . (ctx.env.config.migrationsDir </>) . T.unpack) index
    filter ("INSERT INTO jhi_user " `T.isInfixOf`) contents `shouldBe` []

  it "does nothing when run again" $ do
    earlier <- appliedNames ctx
    runMigrations ctx.env.config.migrationsDir ctx.env.pool (\_ -> pure ())
    appliedNames ctx `shouldReturn` earlier

  around withScratch $ do
    it "applies a new file once and leaves earlier ones alone" $ \directory -> do
      let first = ("spec_1.sql", "CREATE TABLE spec_migration (id int)")
          second = ("spec_2.sql", "ALTER TABLE spec_migration ADD COLUMN note text")
      writeMigrations directory [first]
      run directory
      writeMigrations directory [first, second]
      run directory
      run directory
      applied <- appliedNames ctx
      filter ("spec_" `T.isPrefixOf`) applied `shouldBe` ["spec_1.sql", "spec_2.sql"]

    it "refuses to start when an applied file was edited" $ \directory -> do
      writeMigrations directory [("spec_3.sql", "CREATE TABLE spec_edited (id int)")]
      run directory
      writeMigrations directory [("spec_3.sql", "CREATE TABLE spec_edited (id bigint)")]
      try (run directory) `shouldReturn` Left (ChangedAfterApply "spec_3.sql")

    it "rolls back every file of a run when one fails" $ \directory -> do
      writeMigrations directory [("spec_4.sql", "CREATE TABLE spec_rolled_back (id int)"), ("spec_5.sql", "THIS IS NOT SQL")]
      _ <- try (run directory) :: IO (Either SomeException ())
      applied <- appliedNames ctx
      applied `shouldNotContain` ["spec_4.sql"]
 where
  run directory = runMigrations directory ctx.env.pool (\_ -> pure ())
  withScratch action = do
    temporary <- getTemporaryDirectory
    let directory = temporary </> "jhipster-migration-spec"
    removePathForcibly directory
    () <- action directory
    removePathForcibly directory
