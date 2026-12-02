-- | Authentication and the routes a user manages the own account with.
module JHipster.Account
  ( AccountApi
  , accountServer
  ) where

import App.Model (EntityField (..), User (..))
import Control.Monad (unless)
import Control.Monad.IO.Class (liftIO)
import Data.ByteString.Lazy qualified as LBS
import Data.Foldable (for_)
import Data.List (nub)
import Data.List.NonEmpty (NonEmpty (..))
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Time (addUTCTime, getCurrentTime)
import Database.Persist.Sql (Entity (..), fromSqlKey, update, (=.))
import JHipster.Auth (AuthUser (..), Protected, issueToken, requireUser, userAuthority)
import JHipster.Env (AppM, failWith, orFail, runDb)
import JHipster.Error (AppError (..), emailAlreadyUsed, httpProblem, internalError, invalidPassword, loginAlreadyUsed, unauthorized, unauthorizedBare)
import JHipster.Mail (sendActivationMail, sendPasswordResetMail)
import JHipster.User.Repository
import JHipster.User.Types
import JHipster.Validation (Validation, runValidation)
import Network.HTTP.Media ((//))
import Servant
import Servant.Auth.Server (AuthResult)

type AccountApi =
  "authenticate" :> ReqBody '[JSON] Login :> Post '[JSON] (Headers '[Header "Authorization" Text] Token)
    :<|> "authenticate" :> Protected :> Verb 'GET 204 '[JSON] NoContent
    :<|> "register" :> ReqBody '[JSON] AdminUser :> Verb 'POST 201 '[JSON] NoContent
    :<|> "activate" :> QueryParam "key" Text :> Verb 'GET 200 '[JSON] NoContent
    :<|> "account" :> Protected :> Get '[JSON] AdminUser
    :<|> "account" :> Protected :> ReqBody '[JSON] AdminUser :> Verb 'POST 200 '[JSON] NoContent
    :<|> "account" :> "change-password" :> Protected :> ReqBody '[JSON] PasswordChange :> Verb 'POST 200 '[JSON] NoContent
    :<|> "account" :> "reset-password" :> "init" :> ReqBody '[PlainBody] Text :> Verb 'POST 200 '[JSON] NoContent
    :<|> "account" :> "reset-password" :> "finish" :> ReqBody '[JSON] KeyAndPassword :> Verb 'POST 200 '[JSON] NoContent

-- | The email of a password reset request. Clients send it as @text/plain@,
-- with or without a charset.
data PlainBody

instance Accept PlainBody where
  contentTypes _ = ("text" // "plain") :| ["application" // "json", "application" // "octet-stream"]

instance MimeUnrender PlainBody Text where
  mimeUnrender _ = either (Left . show) Right . TE.decodeUtf8' . LBS.toStrict

accountServer :: ServerT AccountApi AppM
accountServer =
  authenticate
    :<|> isAuthenticated
    :<|> register
    :<|> activate
    :<|> getAccount
    :<|> saveAccount
    :<|> changePassword
    :<|> requestPasswordReset
    :<|> finishPasswordReset

validated :: Text -> Validation a -> AppM a
validated objectName = either failWith pure . runValidation objectName

accountProblem :: Text -> AppError
accountProblem = httpProblem 400 "Account resource request invalid"

-- | The username may be a login or an email.
authenticate :: Login -> AppM (Headers '[Header "Authorization" Text] Token)
authenticate body = do
  (username, password) <- validated "loginVM" (validateLogin body)
  found <- runDb $ do
    byEmail <- if T.any (== '@') username then findByEmail username else pure Nothing
    maybe (findByLogin username) (pure . Just) byEmail
  Entity key user <- orFail badCredentials found
  unless (verifyPassword user.userPasswordHash password) (failWith badCredentials)
  unless user.userActivated $
    failWith (httpProblem 500 "Internal Server Error" ("User " <> user.userLogin <> " was not activated"))
  authorities <- runDb (authoritiesOf key)
  token <- issueToken AuthUser{login = user.userLogin, userId = fromSqlKey key, authorities} (fromMaybe False body.rememberMe)
  pure (addHeader ("Bearer " <> token) (Token token))
 where
  badCredentials = unauthorized "Bad credentials"

isAuthenticated :: AuthResult AuthUser -> AppM NoContent
isAuthenticated auth = NoContent <$ requireUser auth

-- | A registration that was never activated does not block its login or
-- email for a new one. Every other account does, also one an administrator
-- deactivated, and also when the text is its login and the new user wants it
-- as email or the other way round.
register :: AdminUser -> AppM NoContent
register body = do
  valid <- validated "managedUserVM" (validateUser True body)
  login <- orFail internalError valid.login
  password <- orFail invalidPassword valid.password
  hashed <- hashPassword password >>= orFail internalError
  activationKey <- randomKey
  now <- liftIO getCurrentTime
  outcome <- runDb $ do
    loginHolders <- usersWithIdentifier login
    emailHolders <- maybe (pure []) usersWithIdentifier valid.email
    let blocks = not . isPendingRegistration . entityVal
    case () of
      _ | any blocks loginHolders -> pure (Left loginAlreadyUsed)
      _ | any blocks emailHolders -> pure (Left emailAlreadyUsed)
      _ -> do
        for_ (nub (map entityKey (loginHolders <> emailHolders))) deleteUser
        Right
          <$> insertUser
            NewUser
              { login
              , passwordHash = hashed
              , firstName = valid.firstName
              , lastName = valid.lastName
              , email = valid.email
              , imageUrl = valid.imageUrl
              , activated = False
              , langKey = valid.langKey
              , activationKey = Just activationKey
              , resetKey = Nothing
              , resetDate = Nothing
              , createdBy = "system"
              , now
              , authorities = [userAuthority]
              }
  Entity _ created <- either failWith pure outcome
  for_ created.userEmail (`sendActivationMail` activationKey)
  pure NoContent

activate :: Maybe Text -> AppM NoContent
activate = \case
  Nothing -> failWith (httpProblem 400 "Bad Request" "Required request parameter 'key' is not present")
  Just key -> do
    activated <- runDb $ do
      found <- findByActivationKey key
      for_ found $ \(Entity userId _) -> update userId [UserActivated =. True, UserActivationKey =. Nothing]
      pure found
    NoContent <$ orFail (accountProblem "No user was found for this activation key") activated

currentUser :: AuthResult AuthUser -> AppM (Entity User)
currentUser auth = do
  principal <- requireUser auth
  runDb (findById principal.userId) >>= orFail unauthorizedBare

getAccount :: AuthResult AuthUser -> AppM AdminUser
getAccount auth = do
  user <- currentUser auth
  adminUser user <$> runDb (authoritiesOf (entityKey user))

saveAccount :: AuthResult AuthUser -> AdminUser -> AppM NoContent
saveAccount auth body = do
  Entity userId user <- currentUser auth
  valid <- validated "adminUser" (validateUser False body{login = Just user.userLogin})
  now <- liftIO getCurrentTime
  outcome <- runDb $ do
    emailHolders <- maybe (pure []) usersWithIdentifier valid.email
    if any ((/= userId) . entityKey) emailHolders
      then pure (Left emailAlreadyUsed)
      else
        Right
          <$> update
            userId
            [ UserFirstName =. valid.firstName
            , UserLastName =. valid.lastName
            , UserEmail =. (T.toLower <$> valid.email)
            , UserLangKey =. valid.langKey
            , UserImageUrl =. valid.imageUrl
            , UserLastModifiedBy =. Just user.userLogin
            , UserLastModifiedDate =. Just now
            ]
  NoContent <$ either failWith pure outcome

changePassword :: AuthResult AuthUser -> PasswordChange -> AppM NoContent
changePassword auth body = do
  Entity userId user <- currentUser auth
  newPassword <- orFail invalidPassword body.newPassword
  unless (validPassword newPassword) (failWith invalidPassword)
  unless (maybe False (verifyPassword user.userPasswordHash) body.currentPassword) (failWith invalidPassword)
  hashed <- hashPassword newPassword >>= orFail internalError
  NoContent <$ runDb (update userId [UserPasswordHash =. hashed])

-- | Always answers 200, so the route does not reveal which emails exist.
requestPasswordReset :: Text -> AppM NoContent
requestPasswordReset rawEmail = do
  resetKey <- randomKey
  now <- liftIO getCurrentTime
  let email = T.strip (T.dropAround (== '"') (T.strip rawEmail))
  found <- runDb $ do
    user <- findByEmail email
    case user of
      Just (Entity userId existing) | existing.userActivated -> do
        update userId [UserResetKey =. Just resetKey, UserResetDate =. Just now]
        pure (Just existing)
      _ -> pure Nothing
  for_ (found >>= (.userEmail)) (`sendPasswordResetMail` resetKey)
  pure NoContent

-- | Reset keys are valid for one day.
finishPasswordReset :: KeyAndPassword -> AppM NoContent
finishPasswordReset body = do
  newPassword <- orFail invalidPassword body.newPassword
  unless (validPassword newPassword) (failWith invalidPassword)
  hashed <- hashPassword newPassword >>= orFail internalError
  now <- liftIO getCurrentTime
  let fresh user = maybe False (> addUTCTime (-86400) now) user.userResetDate
  done <- runDb $ do
    found <- maybe (pure Nothing) findByResetKey body.key
    case found of
      Just (Entity userId user) | fresh user -> do
        update userId [UserPasswordHash =. hashed, UserResetKey =. Nothing, UserResetDate =. Nothing]
        pure True
      _ -> pure False
  unless done (failWith (accountProblem "No user was found for this reset key"))
  pure NoContent
