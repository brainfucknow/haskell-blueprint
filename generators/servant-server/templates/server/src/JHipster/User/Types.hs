-- | Wire types of the account and user management routes.
module JHipster.User.Types
  ( AdminUser (..)
  , KeyAndPassword (..)
  , Login (..)
  , PasswordChange (..)
  , PublicUser (..)
  , Token (..)
  , adminUser
  , userRef
  , validPassword
  , validateLogin
  , validateUser
  ) where

import App.Model (User (..))
import Data.Aeson (FromJSON (..), ToJSON (..), object, withObject, (.:), (.:?), (.=))
import Data.ByteString qualified as BS
import Data.Int (Int64)
import Data.Maybe (isNothing)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Time (UTCTime)
import Database.Persist.Sql (Entity (..), fromSqlKey)
import JHipster.Types (Ref, refWith)
import JHipster.Validation (Validation, check, matches, required, size)

-- | @AdminUserDTO@ of the reference, with the password a registration adds.
data AdminUser = AdminUser
  { id :: Maybe Int64
  , login :: Maybe Text
  , firstName :: Maybe Text
  , lastName :: Maybe Text
  , email :: Maybe Text
  , imageUrl :: Maybe Text
  , activated :: Maybe Bool
  , langKey :: Maybe Text
  , createdBy :: Maybe Text
  , createdDate :: Maybe UTCTime
  , lastModifiedBy :: Maybe Text
  , lastModifiedDate :: Maybe UTCTime
  , authorities :: Maybe [Text]
  , password :: Maybe Text
  }
  deriving (Eq, Show)

instance FromJSON AdminUser where
  parseJSON = withObject "user" $ \o ->
    AdminUser
      <$> o .:? "id"
      <*> o .:? "login"
      <*> o .:? "firstName"
      <*> o .:? "lastName"
      <*> o .:? "email"
      <*> o .:? "imageUrl"
      <*> o .:? "activated"
      <*> o .:? "langKey"
      <*> o .:? "createdBy"
      <*> o .:? "createdDate"
      <*> o .:? "lastModifiedBy"
      <*> o .:? "lastModifiedDate"
      <*> o .:? "authorities"
      <*> o .:? "password"

instance ToJSON AdminUser where
  toJSON u =
    object
      [ "id" .= u.id
      , "login" .= u.login
      , "firstName" .= u.firstName
      , "lastName" .= u.lastName
      , "email" .= u.email
      , "imageUrl" .= u.imageUrl
      , "activated" .= u.activated
      , "langKey" .= u.langKey
      , "createdBy" .= u.createdBy
      , "createdDate" .= u.createdDate
      , "lastModifiedBy" .= u.lastModifiedBy
      , "lastModifiedDate" .= u.lastModifiedDate
      , "authorities" .= u.authorities
      ]

adminUser :: Entity User -> [Text] -> AdminUser
adminUser (Entity key user) authorities =
  AdminUser
    { id = Just (fromSqlKey key)
    , login = Just user.userLogin
    , firstName = user.userFirstName
    , lastName = user.userLastName
    , email = user.userEmail
    , imageUrl = user.userImageUrl
    , activated = Just user.userActivated
    , langKey = user.userLangKey
    , createdBy = Just user.userCreatedBy
    , createdDate = user.userCreatedDate
    , lastModifiedBy = user.userLastModifiedBy
    , lastModifiedDate = user.userLastModifiedDate
    , authorities = Just authorities
    , password = Nothing
    }

-- | A user nested in an entity: the id and the login, nothing else.
userRef :: Entity User -> Ref
userRef (Entity key user) = refWith (fromSqlKey key) ["login" .= user.userLogin]

-- | What any authenticated user may see of another user.
data PublicUser = PublicUser
  { id :: Int64
  , login :: Text
  }
  deriving (Eq, Show)

instance ToJSON PublicUser where
  toJSON u = object ["id" .= u.id, "login" .= u.login]

data Login = Login
  { username :: Maybe Text
  , password :: Maybe Text
  , rememberMe :: Maybe Bool
  }
  deriving (Eq, Show)

instance FromJSON Login where
  parseJSON = withObject "login" $ \o -> Login <$> o .:? "username" <*> o .:? "password" <*> o .:? "rememberMe"

newtype Token = Token {idToken :: Text}
  deriving (Eq, Show)

instance ToJSON Token where
  toJSON t = object ["id_token" .= t.idToken]

instance FromJSON Token where
  parseJSON = withObject "token" $ \o -> Token <$> o .: "id_token"

data PasswordChange = PasswordChange
  { currentPassword :: Maybe Text
  , newPassword :: Maybe Text
  }
  deriving (Eq, Show)

instance FromJSON PasswordChange where
  parseJSON = withObject "password change" $ \o -> PasswordChange <$> o .:? "currentPassword" <*> o .:? "newPassword"

data KeyAndPassword = KeyAndPassword
  { key :: Maybe Text
  , newPassword :: Maybe Text
  }
  deriving (Eq, Show)

instance FromJSON KeyAndPassword where
  parseJSON = withObject "key and password" $ \o -> KeyAndPassword <$> o .:? "key" <*> o .:? "newPassword"

loginPattern :: Text
loginPattern = "^(?>[a-zA-Z0-9!$&*+=?^_`{|}~.-]+@[a-zA-Z0-9-]+(?:\\.[a-zA-Z0-9-]+)*)|(?>[_.@A-Za-z0-9-]+)$"

wellFormedEmail :: Text -> Maybe Text
wellFormedEmail value
  | valid = Nothing
  | otherwise = Just "must be a well-formed email address"
 where
  (local, rest) = T.breakOn "@" value
  domain = T.drop 1 rest
  valid = not (T.null local) && not (T.null domain) && not (T.any (\c -> c == '@' || c == ' ') domain) && not (T.any (== ' ') local)

-- | BCrypt reads a password as a C string of at most 72 bytes. Anything it
-- would cut off or stop at is refused, so two different accepted passwords
-- never hash alike.
hashable :: Text -> Maybe Text
hashable candidate
  | T.any (== '\0') candidate = Just "must not contain a NUL character"
  | BS.length (TE.encodeUtf8 candidate) > 72 = Just "must be at most 72 bytes in UTF-8"
  | otherwise = Nothing

validPassword :: Text -> Bool
validPassword candidate = T.length candidate >= 4 && T.length candidate <= 100 && isNothing (hashable candidate)

-- | The checks of @AdminUserDTO@. With @withPassword@ the body is a
-- registration and the password is checked as well.
validateUser :: Bool -> AdminUser -> Validation AdminUser
validateUser withPassword u =
  u
    <$ required "login" [matches loginPattern, size 1 50] u.login
    <* check "firstName" [size 0 50] u.firstName
    <* check "lastName" [size 0 50] u.lastName
    <* check "email" [wellFormedEmail, size 5 254] u.email
    <* check "imageUrl" [size 0 256] u.imageUrl
    <* check "langKey" [size 2 10] u.langKey
    <* check "password" [size 4 100, hashable] (if withPassword then u.password else Nothing)

validateLogin :: Login -> Validation (Text, Text)
validateLogin body =
  (,)
    <$> required "username" [size 1 254] body.username
    <*> required "password" [size 4 100] body.password
