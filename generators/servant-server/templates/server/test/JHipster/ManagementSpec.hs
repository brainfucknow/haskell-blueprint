module JHipster.ManagementSpec (spec) where

import Data.Aeson (Value (..))
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap qualified as KeyMap
import Data.Text (Text)
import Network.Wai.Test (SResponse (..))
import Test.Hspec
import Test.Hspec.Wai (liftIO, shouldRespondWith, with)
import TestSupport

hasKey :: Text -> SResponse -> Bool
hasKey name response = case bodyOf response of
  Object o -> KeyMap.member (Key.fromText name) o
  _ -> False

spec :: TestContext -> Spec
spec ctx = with (pure ctx.app) $ describe "management" $ do
  it "reports health to anonymous callers without details" $ do
    response <- get' "/management/health" Nothing
    liftIO $ do
      simpleStatus response `shouldBe` toEnum 200
      hasKey "components" response `shouldBe` False

  it "adds the components for administrators" $ do
    token <- adminToken
    response <- get' "/management/health" (Just token)
    liftIO (hasKey "components" response `shouldBe` True)

  it "answers the liveness and readiness probes" $ do
    get' "/management/health/liveness" Nothing `shouldRespondWith` 200
    get' "/management/health/readiness" Nothing `shouldRespondWith` 200

  it "lists the active profiles the clients read" $ do
    response <- get' "/management/info" Nothing
    liftIO $ case bodyOf response of
      Object o -> KeyMap.lookup "activeProfiles" o `shouldBe` Just (Array (pure (String "test")))
      other -> expectationFailure ("unexpected body " <> show other)

  it "sets the security headers and forbids caching of API responses" $ do
    response <- get' "/management/info" Nothing
    liftIO $ do
      headerOf "X-Content-Type-Options" response `shouldBe` Just "nosniff"
      headerOf "X-Frame-Options" response `shouldBe` Just "SAMEORIGIN"
      headerOf "Content-Security-Policy" response `shouldSatisfy` maybe False (/= "")
      headerOf "Cache-Control" response `shouldBe` Just "no-cache, no-store, max-age=0, must-revalidate"

  it "answers unknown API paths with problem JSON" $ do
    response <- get' "/api/does-not-exist" Nothing
    liftIO $ do
      simpleStatus response `shouldBe` toEnum 404
      messageOf response `shouldBe` Just "error.http.404"
