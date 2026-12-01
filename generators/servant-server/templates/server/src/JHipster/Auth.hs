{-# LANGUAGE TypeFamilies #-}
{-# LANGUAGE UndecidableInstances #-}
{-# OPTIONS_GHC -Wno-deprecations #-}

-- | JWT authentication with the claims the JHipster clients and the
-- reference backend use: @sub@ is the login, @auth@ the authorities
-- separated by spaces, @userId@ the user id.
--
-- Deprecations are silenced for 'unregisteredClaims', which jose keeps for
-- exactly this kind of ad hoc claim.
module JHipster.Auth
  ( AuthUser (..)
  , Protected
  , RequireUser
  , adminAuthority
  , isAdmin
  , issueToken
  , jwtSettingsFor
  , requireAdmin
  , requireUser
  , userAuthority
  ) where

import Control.Lens (preview, view, (&), (.~))
import Control.Monad.IO.Class (liftIO)
import Control.Monad.Reader (asks)
import Crypto.JOSE.JWA.JWS (Alg (HS512))
import Crypto.JWT (addClaim, claimSub, emptyClaimsSet, string, stringOrUri, unregisteredClaims)
import Data.Aeson (Value (..), toJSON)
import Data.Aeson.Types (parseEither, parseJSON)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as LBS
import Data.Int (Int64)
import Data.Map.Strict qualified as Map
import Data.Proxy (Proxy (..))
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Time (getCurrentTime)
import Data.Time.Clock.POSIX (posixSecondsToUTCTime, utcTimeToPOSIXSeconds)
import JHipster.Config (Config (..))
import JHipster.Env (AppM, Env (..), failWith)
import JHipster.Error (forbiddenBare, internalError, unauthorizedBare)
import Network.HTTP.Types (hAuthorization)
import Network.Wai (Request, requestHeaders)
import Servant (HasContextEntry (..), HasServer (..), err401, (:>))
import Servant.Auth.Server (AuthResult (..), FromJWT (..), JWTSettings (..), ToJWT (..), defaultJWTSettings, fromSecret, makeJWT, verifyJWT)
import Servant.Server.Internal.Delayed (addAuthCheck)
import Servant.Server.Internal.DelayedIO (delayedFailFatal, withRequest)

data AuthUser = AuthUser
  { login :: Text
  , userId :: Int64
  , authorities :: [Text]
  }
  deriving (Eq, Show)

instance ToJWT AuthUser where
  encodeJWT user =
    emptyClaimsSet
      & claimSub .~ preview stringOrUri (T.unpack user.login)
      & addClaim "auth" (String (T.unwords user.authorities))
      & addClaim "userId" (toJSON user.userId)

instance FromJWT AuthUser where
  decodeJWT claims = do
    login <- maybe (Left "missing sub") Right (view claimSub claims >>= preview string)
    let extra = view unregisteredClaims claims
    authorities <- case Map.lookup "auth" extra of
      Just (String joined) -> Right (T.words joined)
      _ -> Left "missing auth"
    userId <- case Map.lookup "userId" extra of
      Just value -> either (Left . T.pack) Right (parseEither parseJSON value)
      Nothing -> Left "missing userId"
    pure AuthUser{login, userId, authorities}

-- | Put this in front of a route to hand its handler the result of checking
-- the bearer token. Only the @Authorization@ header is read. Unlike
-- servant-auth's own @Auth@ combinator it never sets a cookie, so the API
-- stays stateless.
data Protected

instance (HasServer api context, HasContextEntry context JWTSettings) => HasServer (Protected :> api) context where
  type ServerT (Protected :> api) m = AuthResult AuthUser -> ServerT api m

  hoistServerWithContext _ contextProxy transform server =
    hoistServerWithContext (Proxy @api) contextProxy transform . server

  route _ context server =
    route (Proxy @api) context (server `addAuthCheck` withRequest (liftIO . checkToken settings))
   where
    settings = getContextEntry context :: JWTSettings

checkToken :: JWTSettings -> Request -> IO (AuthResult AuthUser)
checkToken settings request =
  case lookup hAuthorization (requestHeaders request) >>= BS.stripPrefix "Bearer " of
    Nothing -> pure Indefinite
    Just token -> maybe BadPassword Authenticated <$> verifyJWT settings token

adminAuthority, userAuthority :: Text
adminAuthority = "ROLE_ADMIN"
userAuthority = "ROLE_USER"

jwtSettingsFor :: ByteString -> JWTSettings
jwtSettingsFor secret = (defaultJWTSettings (fromSecret secret)){jwtAlg = Just HS512}

isAdmin :: AuthUser -> Bool
isAdmin user = adminAuthority `elem` user.authorities

requireUser :: AuthResult AuthUser -> AppM AuthUser
requireUser = \case
  Authenticated user -> pure user
  _ -> failWith unauthorizedBare

requireAdmin :: AuthResult AuthUser -> AppM AuthUser
requireAdmin result = do
  user <- requireUser result
  if isAdmin user then pure user else failWith forbiddenBare

-- | Put this in front of routes that always need a user. A request without
-- a valid token is answered with 401 before its body is read, so anonymous
-- callers never reach the JSON decoders.
data RequireUser

instance (HasServer api context, HasContextEntry context JWTSettings) => HasServer (RequireUser :> api) context where
  type ServerT (RequireUser :> api) m = AuthUser -> ServerT api m

  hoistServerWithContext _ contextProxy transform server =
    hoistServerWithContext (Proxy @api) contextProxy transform . server

  route _ context server =
    route (Proxy @api) context (server `addAuthCheck` withRequest check)
   where
    settings = getContextEntry context :: JWTSettings
    check request =
      liftIO (checkToken settings request) >>= \case
        Authenticated user -> pure user
        _ -> delayedFailFatal err401

issueToken :: AuthUser -> Bool -> AppM Text
issueToken user rememberMe = do
  config <- asks (.config)
  settings <- asks (.jwtSettings)
  now <- liftIO getCurrentTime
  let validity = if rememberMe then config.jwtValidityRememberMeSeconds else config.jwtValiditySeconds
  -- Whole seconds, so that exp is an integer NumericDate.
  let expiry = posixSecondsToUTCTime (fromIntegral (validity + floor (utcTimeToPOSIXSeconds now)))
  signed <- liftIO (makeJWT user settings (Just expiry))
  either (const (failWith internalError)) (pure . TE.decodeUtf8Lenient . LBS.toStrict) signed
