module JHipster.AccountSpec (spec) where

import App.Model (EntityField (..), User (..))
import Data.Aeson (Value (..), object, (.=))
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString (ByteString)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Database.Persist.Sql (Entity (..), runSqlPool, selectFirst, (==.))
import JHipster.Env (Env (..))
import Network.HTTP.Types (hContentType, methodPost, methodPut)
import Network.Wai.Test (SResponse (..))
import Test.Hspec
import Test.Hspec.Wai (liftIO, request, shouldRespondWith, with)
import TestSupport

findUser :: TestContext -> Text -> IO (Maybe User)
findUser ctx login = fmap entityVal <$> runSqlPool (selectFirst [UserLogin ==. login] []) ctx.env.pool

registration :: Text -> Text -> Value
registration login email = object ["login" .= login, "email" .= email, "password" .= ("password" :: Text), "langKey" .= ("en" :: Text)]

credentials :: Text -> Text -> Value
credentials username password = object ["username" .= username, "password" .= password]

spec :: TestContext -> Spec
spec ctx = with (pure ctx.app) $ describe "account" $ do
  describe "POST /api/authenticate" $ do
    it "returns a token in the body and in the Authorization header" $ do
      response <- send methodPost "/api/authenticate" Nothing (Just (credentials "admin" "admin"))
      liftIO $ do
        simpleStatus response `shouldBe` toEnum 200
        case bodyOf response of
          Object o | Just (String token) <- KeyMap.lookup "id_token" o -> headerOf "Authorization" response `shouldBe` Just ("Bearer " <> token)
          other -> expectationFailure ("unexpected body " <> show other)

    it "accepts the email in any case as username" $
      send methodPost "/api/authenticate" Nothing (Just (credentials "ADMIN@localhost" "admin")) `shouldRespondWith` 200

    it "answers 401 with error.http.401 on a wrong password" $ do
      response <- send methodPost "/api/authenticate" Nothing (Just (credentials "admin" "wrong"))
      liftIO $ do
        simpleStatus response `shouldBe` toEnum 401
        messageOf response `shouldBe` Just "error.http.401"

    it "validates the body" $ do
      response <- send methodPost "/api/authenticate" Nothing (Just (object ["username" .= ("admin" :: Text)]))
      liftIO $ do
        simpleStatus response `shouldBe` toEnum 400
        messageOf response `shouldBe` Just "error.validation"
        hasFieldError "password" response `shouldBe` True

    it "answers 400 without message key on a body that is not JSON" $ do
      response <- request methodPost "/api/authenticate" [(hContentType, "application/json")] "not json"
      liftIO $ do
        simpleStatus response `shouldBe` toEnum 400
        messageOf response `shouldBe` Nothing

  describe "GET /api/authenticate" $ do
    it "answers 204 with a valid token" $ do
      token <- userToken
      get' "/api/authenticate" (Just token) `shouldRespondWith` 204

    it "answers 401 without a token or with a broken one" $ do
      get' "/api/authenticate" Nothing `shouldRespondWith` 401
      get' "/api/authenticate" (Just "not-a-token") `shouldRespondWith` 401

  describe "GET /api/account" $ do
    it "returns the current user with authorities" $ do
      token <- adminToken
      response <- get' "/api/account" (Just token)
      liftIO $ case bodyOf response of
        Object o -> do
          KeyMap.lookup "login" o `shouldBe` Just (String "admin")
          KeyMap.lookup "authorities" o `shouldBe` Just (Array (pure (String "ROLE_USER") <> pure (String "ROLE_ADMIN")))
        other -> expectationFailure ("unexpected body " <> show other)

    it "answers 401 without a token" $
      get' "/api/account" Nothing `shouldRespondWith` 401

    it "keeps the API stateless: no response sets a cookie" $ do
      token <- adminToken
      response <- get' "/api/account" (Just token)
      liftIO (headerOf "Set-Cookie" response `shouldBe` Nothing)

  describe "registration and activation" $ do
    it "creates an inactive user that can log in after activation" $ do
      send methodPost "/api/register" Nothing (Just (registration "newcomer" "Newcomer@Example.com")) `shouldRespondWith` 201
      send methodPost "/api/authenticate" Nothing (Just (credentials "newcomer" "password")) `shouldRespondWith` 500
      created <- liftIO (findUser ctx "newcomer")
      liftIO ((created >>= (.userEmail)) `shouldBe` Just "newcomer@example.com")
      case created >>= (.userActivationKey) of
        Nothing -> liftIO (expectationFailure "no activation key")
        Just key -> do
          get' ("/api/activate?key=" <> encodeUtf8' key) Nothing `shouldRespondWith` 200
          send methodPost "/api/authenticate" Nothing (Just (credentials "newcomer" "password")) `shouldRespondWith` 200

    it "rejects a login that is taken by an activated user" $ do
      response <- send methodPost "/api/register" Nothing (Just (registration "admin" "other@example.com"))
      liftIO $ do
        simpleStatus response `shouldBe` toEnum 400
        messageOf response `shouldBe` Just "error.userexists"

    it "rejects an email that is taken by an activated user" $ do
      response <- send methodPost "/api/register" Nothing (Just (registration "someone" "admin@localhost"))
      liftIO (messageOf response `shouldBe` Just "error.emailexists")

    it "lets a registration replace one that was never activated" $ do
      send methodPost "/api/register" Nothing (Just (registration "pending" "pending@example.com")) `shouldRespondWith` 201
      send methodPost "/api/register" Nothing (Just (registration "pending" "pending2@example.com")) `shouldRespondWith` 201

    it "does not let a registration replace an account an administrator deactivated" $ do
      admin <- adminToken
      let managed = object ["login" .= ("disabled" :: Text), "email" .= ("disabled@example.com" :: Text), "authorities" .= (["ROLE_USER"] :: [Text])]
      created <- send methodPost "/api/admin/users" (Just admin) (Just managed)
      let deactivated = object ["id" .= createdId created, "login" .= ("disabled" :: Text), "email" .= ("disabled@example.com" :: Text), "activated" .= False]
      send methodPut "/api/admin/users" (Just admin) (Just deactivated) `shouldRespondWith` 200
      sameLogin <- send methodPost "/api/register" Nothing (Just (registration "disabled" "elsewhere@example.com"))
      sameEmail <- send methodPost "/api/register" Nothing (Just (registration "someoneelse" "disabled@example.com"))
      liftIO (map messageOf [sameLogin, sameEmail] `shouldBe` map Just ["error.userexists", "error.emailexists"])
      get' "/api/admin/users/disabled" (Just admin) `shouldRespondWith` 200

    it "does not let an email take the login of another account, or a login its email" $ do
      asEmail <- send methodPost "/api/register" Nothing (Just (registration "shadow1" "admin"))
      asLogin <- send methodPost "/api/register" Nothing (Just (registration "admin@localhost" "shadow2@example.com"))
      liftIO $ do
        simpleStatus asEmail `shouldBe` toEnum 400
        messageOf asLogin `shouldBe` Just "error.userexists"
      send methodPost "/api/authenticate" Nothing (Just (credentials "admin@localhost" "admin")) `shouldRespondWith` 200

    it "rejects passwords bcrypt would cut off" $ do
      let long = T.replicate 73 "a"
      response <- send methodPost "/api/register" Nothing (Just (object ["login" .= ("longpw" :: Text), "email" .= ("longpw@example.com" :: Text), "password" .= long]))
      liftIO $ do
        messageOf response `shouldBe` Just "error.validation"
        hasFieldError "password" response `shouldBe` True
      token <- userToken
      send methodPost "/api/account/change-password" (Just token) (Just (object ["currentPassword" .= ("user" :: Text), "newPassword" .= long])) `shouldRespondWith` 400

    it "validates login, email and password" $ do
      response <- send methodPost "/api/register" Nothing (Just (object ["login" .= ("bad login!" :: Text), "email" .= ("nope" :: Text), "password" .= ("abc" :: Text)]))
      liftIO $ do
        messageOf response `shouldBe` Just "error.validation"
        map (`hasFieldError` response) ["login", "email", "password"] `shouldBe` [True, True, True]

    it "answers 400 on an unknown activation key" $
      get' "/api/activate?key=unknown" Nothing `shouldRespondWith` 400

  describe "POST /api/account" $ do
    it "updates the profile of the current user" $ do
      token <- userToken
      let body = object ["login" .= ("user" :: Text), "firstName" .= ("Changed" :: Text), "lastName" .= ("User" :: Text), "email" .= ("user@localhost" :: Text), "langKey" .= ("sv" :: Text)]
      send methodPost "/api/account" (Just token) (Just body) `shouldRespondWith` 200
      updated <- liftIO (findUser ctx "user")
      liftIO (((,) <$> (updated >>= (.userFirstName)) <*> (updated >>= (.userLangKey))) `shouldBe` Just ("Changed", "sv"))

    it "rejects the email of another user" $ do
      token <- userToken
      response <- send methodPost "/api/account" (Just token) (Just (object ["email" .= ("admin@localhost" :: Text)]))
      liftIO (messageOf response `shouldBe` Just "error.emailexists")

  describe "passwords" $ do
    it "rejects a wrong current password and a new password that is too short" $ do
      token <- userToken
      send methodPost "/api/account/change-password" (Just token) (Just (object ["currentPassword" .= ("wrong" :: Text), "newPassword" .= ("newpassword" :: Text)])) `shouldRespondWith` 400
      send methodPost "/api/account/change-password" (Just token) (Just (object ["currentPassword" .= ("user" :: Text), "newPassword" .= ("abc" :: Text)])) `shouldRespondWith` 400

    it "changes the password" $ do
      send methodPost "/api/register" Nothing (Just (registration "changer" "changer@example.com")) `shouldRespondWith` 201
      key <- liftIO ((>>= (.userActivationKey)) <$> findUser ctx "changer")
      get' ("/api/activate?key=" <> maybe "" encodeUtf8' key) Nothing `shouldRespondWith` 200
      token <- tokenFor "changer" "password"
      send methodPost "/api/account/change-password" (Just token) (Just (object ["currentPassword" .= ("password" :: Text), "newPassword" .= ("another" :: Text)])) `shouldRespondWith` 200
      send methodPost "/api/authenticate" Nothing (Just (credentials "changer" "another")) `shouldRespondWith` 200

    it "answers 200 to a reset request whether the email exists or not" $ do
      request methodPost "/api/account/reset-password/init" [(hContentType, "text/plain")] "nobody@example.com" `shouldRespondWith` 200
      request methodPost "/api/account/reset-password/init" [(hContentType, "text/plain;charset=UTF-8")] "admin@localhost" `shouldRespondWith` 200

    it "resets the password with the key from the mail" $ do
      send methodPost "/api/register" Nothing (Just (registration "forgetful" "forgetful@example.com")) `shouldRespondWith` 201
      activation <- liftIO ((>>= (.userActivationKey)) <$> findUser ctx "forgetful")
      get' ("/api/activate?key=" <> maybe "" encodeUtf8' activation) Nothing `shouldRespondWith` 200
      request methodPost "/api/account/reset-password/init" [(hContentType, "text/plain")] "forgetful@example.com" `shouldRespondWith` 200
      resetKey <- liftIO ((>>= (.userResetKey)) <$> findUser ctx "forgetful")
      send methodPost "/api/account/reset-password/finish" Nothing (Just (object ["key" .= resetKey, "newPassword" .= ("recovered" :: Text)])) `shouldRespondWith` 200
      send methodPost "/api/authenticate" Nothing (Just (credentials "forgetful" "recovered")) `shouldRespondWith` 200

    it "answers 400 on an unknown reset key" $
      send methodPost "/api/account/reset-password/finish" Nothing (Just (object ["key" .= ("unknown" :: Text), "newPassword" .= ("recovered" :: Text)])) `shouldRespondWith` 400

encodeUtf8' :: Text -> ByteString
encodeUtf8' = TE.encodeUtf8
