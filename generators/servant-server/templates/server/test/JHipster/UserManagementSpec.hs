module JHipster.UserManagementSpec (spec) where

import App.Info (alertPrefix)
import Data.Aeson (Value (..), object, (.=))
import Data.Aeson.KeyMap qualified as KeyMap
import Data.Text (Text)
import Data.Time (getCurrentTime)
import Database.Persist.Sql (runSqlPool)
import JHipster.Env (Env (..))
import JHipster.User.Repository (provisionAdmin)
import Network.HTTP.Types (methodDelete, methodPost, methodPut)
import Network.Wai.Test (SResponse (..))
import Test.Hspec
import Test.Hspec.Wai (liftIO, shouldRespondWith, with)
import TestSupport

newUser :: Text -> Text -> Value
newUser login email = object ["login" .= login, "email" .= email, "langKey" .= ("en" :: Text), "authorities" .= (["ROLE_USER"] :: [Text])]

spec :: TestContext -> Spec
spec ctx = with (pure ctx.app) $ describe "user management" $ do
  describe "GET /api/admin/users" $ do
    it "is for administrators only" $ do
      get' "/api/admin/users" Nothing `shouldRespondWith` 401
      token <- userToken
      get' "/api/admin/users" (Just token) `shouldRespondWith` 403

    it "pages with X-Total-Count and Link" $ do
      token <- adminToken
      response <- get' "/api/admin/users?page=0&size=1&sort=id,asc" (Just token)
      liftIO $ do
        simpleStatus response `shouldBe` toEnum 200
        headerOf "X-Total-Count" response `shouldSatisfy` (/= Nothing)
        headerOf "Link" response `shouldSatisfy` maybe False (/= "")
        case bodyOf response of
          Array users -> length users `shouldBe` 1
          other -> expectationFailure ("unexpected body " <> show other)

    it "answers 400 on a sort property outside the allowed list" $ do
      token <- adminToken
      get' "/api/admin/users?sort=passwordHash,asc" (Just token) `shouldRespondWith` 400

  describe "user lifecycle" $ do
    it "creates, reads, updates and deletes a user" $ do
      token <- adminToken
      created <- send methodPost "/api/admin/users" (Just token) (Just (newUser "Managed" "managed@example.com"))
      liftIO $ do
        simpleStatus created `shouldBe` toEnum 201
        headerOf "Location" created `shouldBe` Just "/api/admin/users/managed"
        headerOf ("X-" <> alertPrefix <> "-alert") created `shouldBe` Just "userManagement.created"
      get' "/api/admin/users/managed" (Just token) `shouldRespondWith` 200
      let changed = object ["id" .= createdId created, "login" .= ("managed" :: Text), "email" .= ("managed@example.com" :: Text), "firstName" .= ("Changed" :: Text), "activated" .= True, "authorities" .= (["ROLE_USER", "ROLE_ADMIN"] :: [Text])]
      updated <- send methodPut "/api/admin/users" (Just token) (Just changed)
      liftIO $ case bodyOf updated of
        Object o -> KeyMap.lookup "firstName" o `shouldBe` Just (String "Changed")
        other -> expectationFailure ("unexpected body " <> show other)
      send methodPut "/api/admin/users/managed" (Just token) (Just changed) `shouldRespondWith` 200
      send methodDelete "/api/admin/users/managed" (Just token) Nothing `shouldRespondWith` 204
      get' "/api/admin/users/managed" (Just token) `shouldRespondWith` 404

    it "rejects an id, a taken login and a taken email on create" $ do
      token <- adminToken
      withId <- send methodPost "/api/admin/users" (Just token) (Just (object ["id" .= (99 :: Int), "login" .= ("withid" :: Text), "email" .= ("withid@example.com" :: Text)]))
      takenLogin <- send methodPost "/api/admin/users" (Just token) (Just (newUser "admin" "fresh@example.com"))
      takenEmail <- send methodPost "/api/admin/users" (Just token) (Just (newUser "fresh" "admin@localhost"))
      liftIO (map messageOf [withId, takenLogin, takenEmail] `shouldBe` map Just ["error.idexists", "error.userexists", "error.emailexists"])

    it "answers 404 when updating an unknown id" $ do
      token <- adminToken
      send methodPut "/api/admin/users" (Just token) (Just (object ["id" .= (999999 :: Int), "login" .= ("ghost" :: Text), "email" .= ("ghost@example.com" :: Text)])) `shouldRespondWith` 404

    it "answers 204 when deleting a login that does not exist" $ do
      token <- adminToken
      send methodDelete "/api/admin/users/nobody" (Just token) Nothing `shouldRespondWith` 204

  describe "the first administrator" $ do
    it "is only created while no administrator exists" $ do
      created <- liftIO $ do
        now <- getCurrentTime
        runSqlPool (provisionAdmin "not-a-real-hash" now) ctx.env.pool
      liftIO (created `shouldBe` False)
      send methodPost "/api/authenticate" Nothing (Just (object ["username" .= ("admin" :: Text), "password" .= ("admin" :: Text)])) `shouldRespondWith` 200

  describe "GET /api/users" $ do
    it "shows id and login to any authenticated user" $ do
      token <- userToken
      response <- get' "/api/users?sort=id,asc" (Just token)
      liftIO $ case bodyOf response of
        Array users -> take 1 (foldr (:) [] users) `shouldBe` [object ["id" .= (1 :: Int), "login" .= ("admin" :: Text)]]
        other -> expectationFailure ("unexpected body " <> show other)

  describe "authorities" $ do
    it "answers 403 with a problem body to users without ROLE_ADMIN" $ do
      token <- userToken
      response <- get' "/api/authorities" (Just token)
      liftIO $ do
        simpleStatus response `shouldBe` toEnum 403
        messageOf response `shouldBe` Just "error.http.403"

    it "lists, creates and deletes authorities" $ do
      token <- adminToken
      get' "/api/authorities" (Just token) `shouldRespondWith` 200
      send methodPost "/api/authorities" (Just token) (Just (object ["name" .= ("ROLE_SPEC" :: Text)])) `shouldRespondWith` 201
      get' "/api/authorities/ROLE_SPEC" (Just token) `shouldRespondWith` 200
      send methodDelete "/api/authorities/ROLE_SPEC" (Just token) Nothing `shouldRespondWith` 204
      get' "/api/authorities/ROLE_SPEC" (Just token) `shouldRespondWith` 404
