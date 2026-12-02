-- | Queries on the built-in users and authorities.
module JHipster.User.Repository
  ( NewUser (..)
  , authoritiesOf
  , deleteUser
  , findByActivationKey
  , findByEmail
  , findById
  , findByLogin
  , findByResetKey
  , isPendingRegistration
  , provisionAdmin
  , usersWithIdentifier
  , hashPassword
  , insertUser
  , listAuthorities
  , listUsers
  , randomKey
  , setAuthorities
  , userSortColumn
  , verifyPassword
  ) where

import App.Model
import Control.Monad.IO.Class (MonadIO (..))
import Crypto.BCrypt (HashingPolicy (..), hashPasswordUsingPolicy, validatePassword)
import Crypto.Random (getRandomBytes)
import Data.ByteString (ByteString)
import Data.ByteString.Base16 qualified as Base16
import Data.Int (Int64)
import Data.Maybe (isJust)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Time (UTCTime)
import Database.Persist.Sql
import JHipster.Env (DB)
import JHipster.Pagination (Direction (..), Page (..), PageRequest (..), pageOffset)

-- | BCrypt, cost 10, as the reference backend.
hashPassword :: (MonadIO m) => Text -> m (Maybe Text)
hashPassword plain =
  liftIO (fmap TE.decodeUtf8Lenient <$> hashPasswordUsingPolicy (HashingPolicy 10 "$2b$") (TE.encodeUtf8 plain))

verifyPassword :: Text -> Text -> Bool
verifyPassword hashed plain = validatePassword (TE.encodeUtf8 hashed) (TE.encodeUtf8 plain)

-- | A random key for activation and password reset links.
randomKey :: (MonadIO m) => m Text
randomKey = liftIO (TE.decodeUtf8Lenient . Base16.encode <$> (getRandomBytes 16 :: IO ByteString))

findById :: Int64 -> DB (Maybe (Entity User))
findById key = getEntity (toSqlKey key)

-- | Logins are stored in lower case.
findByLogin :: Text -> DB (Maybe (Entity User))
findByLogin login = getBy (UniqueUserLogin (T.toLower login))

-- | Emails are stored in lower case.
findByEmail :: Text -> DB (Maybe (Entity User))
findByEmail email = selectFirst [UserEmail ==. Just (T.toLower email)] []

-- | Every user that has this text as login or as email. A text may only
-- identify one account, whichever of the two columns it is in: the login
-- form accepts both.
usersWithIdentifier :: Text -> DB [Entity User]
usersWithIdentifier identifier =
  selectList ([UserLogin ==. T.toLower identifier] ||. [UserEmail ==. Just (T.toLower identifier)]) []

-- | A registration that was never activated. An account an administrator
-- deactivated has no activation key and is not one.
isPendingRegistration :: User -> Bool
isPendingRegistration user = not user.userActivated && isJust user.userActivationKey

findByActivationKey :: Text -> DB (Maybe (Entity User))
findByActivationKey key = selectFirst [UserActivationKey ==. Just key] []

findByResetKey :: Text -> DB (Maybe (Entity User))
findByResetKey key = selectFirst [UserResetKey ==. Just key] []

authoritiesOf :: UserId -> DB [Text]
authoritiesOf userId =
  map (unAuthorityKey . userAuthorityAuthorityName . entityVal)
    <$> selectList [UserAuthorityUserId ==. userId] [Desc UserAuthorityAuthorityName]

-- | Replaces the authorities of a user. Names without an authority row are
-- ignored.
setAuthorities :: UserId -> [Text] -> DB ()
setAuthorities userId names = do
  deleteWhere [UserAuthorityUserId ==. userId]
  known <- selectKeysList [AuthorityId <-. map AuthorityKey names] []
  insertMany_ [UserAuthority userId authority | authority <- known]

listAuthorities :: DB [Text]
listAuthorities = map (unAuthorityKey . entityKey) <$> selectList [] [Asc AuthorityId]

data NewUser = NewUser
  { login :: Text
  , passwordHash :: Text
  , firstName :: Maybe Text
  , lastName :: Maybe Text
  , email :: Maybe Text
  , imageUrl :: Maybe Text
  , activated :: Bool
  , langKey :: Maybe Text
  , activationKey :: Maybe Text
  , resetKey :: Maybe Text
  , resetDate :: Maybe UTCTime
  , createdBy :: Text
  , now :: UTCTime
  , authorities :: [Text]
  }

insertUser :: NewUser -> DB (Entity User)
insertUser new = do
  let user =
        User
          { userLogin = T.toLower new.login
          , userPasswordHash = new.passwordHash
          , userFirstName = new.firstName
          , userLastName = new.lastName
          , userEmail = T.toLower <$> new.email
          , userImageUrl = new.imageUrl
          , userActivated = new.activated
          , userLangKey = new.langKey
          , userActivationKey = new.activationKey
          , userResetKey = new.resetKey
          , userCreatedBy = new.createdBy
          , userCreatedDate = Just new.now
          , userResetDate = new.resetDate
          , userLastModifiedBy = Just new.createdBy
          , userLastModifiedDate = Just new.now
          }
  key <- insert user
  setAuthorities key new.authorities
  pure (Entity key user)

-- | Creates the user @admin@ with this password hash unless a user with
-- @ROLE_ADMIN@ exists. Returns whether it did.
provisionAdmin :: Text -> UTCTime -> DB Bool
provisionAdmin passwordHash now = do
  administrators <- count [UserAuthorityAuthorityName ==. AuthorityKey "ROLE_ADMIN"]
  taken <- usersWithIdentifier "admin"
  if administrators > 0 || not (null taken)
    then pure False
    else do
      _ <-
        insertUser
          NewUser
            { login = "admin"
            , passwordHash
            , firstName = Just "Administrator"
            , lastName = Just "Administrator"
            , email = Nothing
            , imageUrl = Nothing
            , activated = True
            , langKey = Just "en"
            , activationKey = Nothing
            , resetKey = Nothing
            , resetDate = Nothing
            , createdBy = "system"
            , now
            , authorities = ["ROLE_ADMIN", "ROLE_USER"]
            }
      pure True

deleteUser :: UserId -> DB ()
deleteUser userId = do
  deleteWhere [UserAuthorityUserId ==. userId]
  delete userId

-- | The sort properties the reference allows on user lists.
userSortColumn :: Bool -> Text -> Maybe (Direction -> SelectOpt User)
userSortColumn admin = \case
  "id" -> Just (by UserId)
  "login" -> Just (by UserLogin)
  "firstName" -> Just (by UserFirstName)
  "lastName" -> Just (by UserLastName)
  "email" -> Just (by UserEmail)
  "activated" -> Just (by UserActivated)
  "langKey" -> Just (by UserLangKey)
  "createdBy" | admin -> Just (by UserCreatedBy)
  "createdDate" | admin -> Just (by UserCreatedDate)
  "lastModifiedBy" | admin -> Just (by UserLastModifiedBy)
  "lastModifiedDate" | admin -> Just (by UserLastModifiedDate)
  _ -> Nothing
 where
  by :: EntityField User a -> Direction -> SelectOpt User
  by column = \case
    Ascending -> Asc column
    Descending -> Desc column

listUsers :: [Filter User] -> [SelectOpt User] -> PageRequest -> DB (Page (Entity User))
listUsers filters ordering request = do
  total <- count filters
  items <- selectList filters (ordering <> [Asc UserId, LimitTo (fromIntegral request.size), OffsetBy (fromIntegral (pageOffset request))])
  pure Page{items, total = fromIntegral total}
