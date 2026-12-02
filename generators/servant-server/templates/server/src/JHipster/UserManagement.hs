-- | User administration, the public user list and authorities.
module JHipster.UserManagement
  ( UserApi
  , userServer
  ) where

import App.Info (alertPrefix)
import App.Model
import Control.Monad (unless, when)
import Control.Monad.IO.Class (liftIO)
import Data.Aeson (FromJSON (..), ToJSON (..), object, withObject, (.:), (.=))
import Data.Foldable (for_, traverse_)
import Data.Maybe (fromMaybe, isJust, isNothing)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Time (getCurrentTime)
import Database.Persist.Sql
import JHipster.Auth (AuthUser (..), Protected, isAdmin, requireAdmin, requireUser)
import JHipster.Env (AppM, DB, failWith, orFail, runDb)
import JHipster.Error (AppError (..), ErrorBody (..), badRequestAlert, emailAlreadyUsed, forbidden, httpProblem, internalError, loginAlreadyUsed, notFound)
import JHipster.Mail (sendCreationMail)
import JHipster.Pagination
import JHipster.Rest (Alerted, Created, alerted)
import JHipster.User.Repository
import JHipster.User.Types
import JHipster.Validation (runValidation)
import Servant
import Servant.Auth.Server (AuthResult)

newtype AuthorityJson = AuthorityJson {name :: Text}

instance ToJSON AuthorityJson where
  toJSON a = object ["name" .= a.name]

instance FromJSON AuthorityJson where
  parseJSON = withObject "authority" $ \o -> AuthorityJson <$> o .: "name"

type UserApi =
  "users" :> Protected :> PageParam :> SizeParam :> SortParams :> Get '[JSON] (Paged [PublicUser])
    :<|> "admin" :> "users" :> Protected :> PageParam :> SizeParam :> SortParams :> Get '[JSON] (Paged [AdminUser])
    :<|> "admin" :> "users" :> Protected :> Capture "login" Text :> Get '[JSON] AdminUser
    :<|> "admin" :> "users" :> Protected :> ReqBody '[JSON] AdminUser :> Verb 'POST 201 '[JSON] (Created AdminUser)
    :<|> "admin" :> "users" :> Protected :> ReqBody '[JSON] AdminUser :> Put '[JSON] (Alerted AdminUser)
    :<|> "admin" :> "users" :> Protected :> Capture "login" Text :> ReqBody '[JSON] AdminUser :> Put '[JSON] (Alerted AdminUser)
    :<|> "admin" :> "users" :> Protected :> Capture "login" Text :> Verb 'DELETE 204 '[JSON] (Alerted NoContent)
    :<|> "authorities" :> Protected :> Get '[JSON] [AuthorityJson]
    :<|> "authorities" :> Protected :> Capture "name" Text :> Get '[JSON] AuthorityJson
    :<|> "authorities" :> Protected :> ReqBody '[JSON] AuthorityJson :> Verb 'POST 201 '[JSON] (Created AuthorityJson)
    :<|> "authorities" :> Protected :> Capture "name" Text :> Verb 'DELETE 204 '[JSON] (Alerted NoContent)

userServer :: ServerT UserApi AppM
userServer =
  publicUsers
    :<|> adminUsers
    :<|> getUser
    :<|> createUser
    :<|> updateUser
    :<|> (\auth _login -> updateUser auth)
    :<|> removeUser
    :<|> getAuthorities
    :<|> getAuthority
    :<|> createAuthority
    :<|> removeAuthority

-- | The reference answers 400 without a body for a sort property that is
-- not in its allow list.
userOrdering :: Bool -> [Text] -> AppM [SelectOpt User]
userOrdering admin rawSort =
  either (const (failWith (httpProblem 400 "Bad Request" "Invalid sort"){body = EmptyBody})) pure $
    resolveSort "userManagement" (userSortColumn admin) (parseSort rawSort)

publicUsers :: AuthResult AuthUser -> Maybe Text -> Maybe Text -> [Text] -> AppM (Paged [PublicUser])
publicUsers auth rawPage rawSize rawSort = do
  _ <- requireUser auth
  ordering <- userOrdering False rawSort
  let request = pageRequest rawPage rawSize
  page <- runDb (listUsers [UserActivated ==. True] ordering request)
  paged request (fmap (\(Entity key user) -> PublicUser{id = fromSqlKey key, login = user.userLogin}) page)

withAuthorities :: Entity User -> DB AdminUser
withAuthorities user = adminUser user <$> authoritiesOf (entityKey user)

adminUsers :: AuthResult AuthUser -> Maybe Text -> Maybe Text -> [Text] -> AppM (Paged [AdminUser])
adminUsers auth rawPage rawSize rawSort = do
  _ <- requireAdmin auth
  ordering <- userOrdering True rawSort
  let request = pageRequest rawPage rawSize
  page <- runDb $ do
    found <- listUsers [] ordering request
    items <- traverse withAuthorities found.items
    pure found{items}
  paged request page

getUser :: AuthResult AuthUser -> Text -> AppM AdminUser
getUser auth login = do
  _ <- requireAdmin auth
  runDb (findByLogin login >>= traverse withAuthorities) >>= orFail notFound

createUser :: AuthResult AuthUser -> AdminUser -> AppM (Created AdminUser)
createUser auth body = do
  admin <- requireAdmin auth
  valid <- either failWith pure (runValidation "adminUser" (validateUser False body))
  when (isJust valid.id) $
    failWith (badRequestAlert "userManagement" "idexists" "A new user cannot already have an ID")
  login <- T.toLower <$> orFail internalError valid.login
  hashed <- randomKey >>= hashPassword >>= orFail internalError
  resetKey <- randomKey
  now <- liftIO getCurrentTime
  outcome <- runDb $ do
    loginHolders <- usersWithIdentifier login
    emailHolders <- maybe (pure []) usersWithIdentifier valid.email
    case (loginHolders, emailHolders) of
      (_ : _, _) -> pure (Left loginAlreadyUsed)
      (_, _ : _) -> pure (Left emailAlreadyUsed)
      _ -> do
        created <-
          insertUser
            NewUser
              { login
              , passwordHash = hashed
              , firstName = valid.firstName
              , lastName = valid.lastName
              , email = valid.email
              , imageUrl = valid.imageUrl
              , activated = True
              , langKey = valid.langKey
              , activationKey = Nothing
              , resetKey = Just resetKey
              , resetDate = Just now
              , createdBy = admin.login
              , now
              , authorities = fromMaybe [] valid.authorities
              }
        Right <$> withAuthorities created
  created <- either failWith pure outcome
  for_ created.email (`sendCreationMail` resetKey)
  pure (addHeader ("/api/admin/users/" <> login) (alerted "userManagement.created" login created))

-- | The user is identified by the id in the body. The clients also put the
-- login in the path, which is accepted and not used, as in the reference.
updateUser :: AuthResult AuthUser -> AdminUser -> AppM (Alerted AdminUser)
updateUser auth body = do
  admin <- requireAdmin auth
  valid <- either failWith pure (runValidation "adminUser" (validateUser False body))
  login <- T.toLower <$> orFail internalError valid.login
  now <- liftIO getCurrentTime
  outcome <- runDb $ do
    loginHolders <- usersWithIdentifier login
    emailHolders <- maybe (pure []) usersWithIdentifier valid.email
    existing <- maybe (pure Nothing) findById valid.id
    let takenByOther = any (\(Entity key _) -> Just (fromSqlKey key) /= valid.id)
    case existing of
      _ | takenByOther emailHolders -> pure (Left emailAlreadyUsed)
      _ | takenByOther loginHolders -> pure (Left loginAlreadyUsed)
      Nothing -> pure (Left notFound)
      Just (Entity userId _) -> do
        update
          userId
          [ UserLogin =. login
          , UserFirstName =. valid.firstName
          , UserLastName =. valid.lastName
          , UserEmail =. (T.toLower <$> valid.email)
          , UserImageUrl =. valid.imageUrl
          , UserActivated =. fromMaybe False valid.activated
          , UserLangKey =. valid.langKey
          , UserLastModifiedBy =. Just admin.login
          , UserLastModifiedDate =. Just now
          ]
        setAuthorities userId (fromMaybe [] valid.authorities)
        updated <- getEntity userId
        maybe (Left notFound) Right <$> traverse withAuthorities updated
  updated <- either failWith pure outcome
  pure (alerted "userManagement.updated" login updated)

-- | Deleting a login that does not exist succeeds, as in the reference.
removeUser :: AuthResult AuthUser -> Text -> AppM (Alerted NoContent)
removeUser auth login = do
  _ <- requireAdmin auth
  runDb (findByLogin login >>= traverse_ (deleteUser . entityKey))
  pure (alerted "userManagement.deleted" login NoContent)

-- | Authority routes answer 403 with a problem body, not an empty one.
requireAuthorityAdmin :: AuthResult AuthUser -> AppM ()
requireAuthorityAdmin auth = do
  user <- requireUser auth
  unless (isAdmin user) (failWith forbidden)

authorityAlert :: Text
authorityAlert = alertPrefix <> ".adminAuthority"

getAuthorities :: AuthResult AuthUser -> AppM [AuthorityJson]
getAuthorities auth = do
  requireAuthorityAdmin auth
  map AuthorityJson <$> runDb listAuthorities

getAuthority :: AuthResult AuthUser -> Text -> AppM AuthorityJson
getAuthority auth name = do
  requireAuthorityAdmin auth
  found <- runDb (get (AuthorityKey name))
  AuthorityJson name <$ orFail notFound found

createAuthority :: AuthResult AuthUser -> AuthorityJson -> AppM (Created AuthorityJson)
createAuthority auth body = do
  requireAuthorityAdmin auth
  inserted <- runDb (insertUnique (Authority body.name))
  when (isNothing inserted) $
    failWith (badRequestAlert "adminAuthority" "idexists" "authority already exists")
  pure (addHeader ("/api/authorities/" <> body.name) (alerted (authorityAlert <> ".created") body.name body))

removeAuthority :: AuthResult AuthUser -> Text -> AppM (Alerted NoContent)
removeAuthority auth name = do
  requireAuthorityAdmin auth
  runDb $ do
    deleteWhere [UserAuthorityAuthorityName ==. AuthorityKey name]
    delete (AuthorityKey name)
  pure (alerted (authorityAlert <> ".deleted") name NoContent)
