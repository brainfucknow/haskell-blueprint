-- | Typed application errors and their problem JSON rendering.
--
-- The shapes follow the JHipster contract: @message@ carries the i18n key the
-- clients translate, @params@ the entity name.
module JHipster.Error
  ( AppError (..)
  , ErrorBody (..)
  , FieldError (..)
  , badRequestAlert
  , emailAlreadyUsed
  , forbidden
  , forbiddenBare
  , httpProblem
  , internalError
  , invalidPassword
  , loginAlreadyUsed
  , notFound
  , problemBody
  , toServerError
  , unauthorized
  , unauthorizedBare
  , unreadable
  , validationFailed
  ) where

import Control.Exception (Exception)
import Data.Aeson (ToJSON (..), Value, encode, object, (.=))
import Data.Aeson.Types (Pair)
import Data.ByteString.Char8 qualified as BS8
import Data.Maybe (catMaybes)
import Data.Text (Text)
import Data.Text qualified as T
import Network.HTTP.Types (hContentType, statusMessage)
import Servant (ServerError (..))

data FieldError = FieldError
  { objectName :: Text
  , field :: Text
  , message :: Text
  }
  deriving (Eq, Show)

instance ToJSON FieldError where
  toJSON e = object ["objectName" .= e.objectName, "field" .= e.field, "message" .= e.message]

data ErrorBody
  = -- | @application/problem+json@
    ProblemBody
  | -- | status only, as Spring Security answers before a controller runs
    EmptyBody
  deriving (Eq, Show)

data AppError = AppError
  { status :: Int
  , title :: Text
  , problemType :: Maybe Text
  -- ^ last path segment of the problem type URI
  , detail :: Maybe Text
  , messageKey :: Maybe Text
  -- ^ the i18n key clients translate, sent as @message@
  , params :: Maybe Text
  , fieldErrors :: [FieldError]
  , body :: ErrorBody
  }
  deriving (Eq, Show)

instance Exception AppError

problemBase :: Text
problemBase = "https://www.jhipster.tech/problem/"

httpProblem :: Int -> Text -> Text -> AppError
httpProblem status title detail =
  AppError
    { status
    , title
    , problemType = Just "problem-with-message"
    , detail = Just detail
    , messageKey = Just ("error.http." <> T.pack (show status))
    , params = Nothing
    , fieldErrors = []
    , body = ProblemBody
    }

-- | @badRequestAlert "department" "idexists"@
badRequestAlert :: Text -> Text -> Text -> AppError
badRequestAlert entityName key detail =
  (httpProblem 400 "Bad Request" detail)
    { messageKey = Just ("error." <> key)
    , params = Just entityName
    }

validationFailed :: [FieldError] -> AppError
validationFailed errors =
  (httpProblem 400 "Method argument not valid" "Validation failed")
    { problemType = Just "constraint-violation"
    , messageKey = Just "error.validation"
    , fieldErrors = errors
    }

-- | A request the server could not decode. No type and no message key.
unreadable :: Text -> AppError
unreadable detail =
  (httpProblem 400 "Bad Request" detail)
    { problemType = Nothing
    , messageKey = Nothing
    }

loginAlreadyUsed :: AppError
loginAlreadyUsed =
  (badRequestAlert "userManagement" "userexists" "Login name already used!")
    { problemType = Just "login-already-used"
    }

emailAlreadyUsed :: AppError
emailAlreadyUsed =
  (badRequestAlert "userManagement" "emailexists" "Email is already in use!")
    { problemType = Just "email-already-used"
    }

invalidPassword :: AppError
invalidPassword =
  (httpProblem 400 "Bad Request" "Incorrect password")
    { problemType = Just "invalid-password"
    }

unauthorized :: Text -> AppError
unauthorized = httpProblem 401 "Unauthorized"

unauthorizedBare :: AppError
unauthorizedBare = (unauthorized "Full authentication is required"){body = EmptyBody}

forbidden :: AppError
forbidden = httpProblem 403 "Forbidden" "Access Denied"

forbiddenBare :: AppError
forbiddenBare = forbidden{body = EmptyBody}

notFound :: AppError
notFound = httpProblem 404 "Not Found" "404 NOT_FOUND"

internalError :: AppError
internalError = httpProblem 500 "Internal Server Error" "Internal Server Error"

-- | The JSON document for a request path.
problemBody :: Text -> AppError -> Value
problemBody path e = object (catMaybes always <> withType)
 where
  always :: [Maybe Pair]
  always =
    [ ("type" .=) . (problemBase <>) <$> e.problemType
    , Just ("title" .= e.title)
    , Just ("status" .= e.status)
    , ("detail" .=) <$> e.detail
    , Just ("instance" .= path)
    ]
  withType :: [Pair]
  withType = case e.problemType of
    Nothing -> []
    Just _ ->
      catMaybes
        [ ("message" .=) <$> e.messageKey
        , ("params" .=) <$> e.params
        , Just ("path" .= path)
        , if null e.fieldErrors then Nothing else Just ("fieldErrors" .= e.fieldErrors)
        ]

toServerError :: Text -> AppError -> ServerError
toServerError path e =
  ServerError
    { errHTTPCode = e.status
    , errReasonPhrase = BS8.unpack (statusMessage (toEnum e.status))
    , errBody = case e.body of
        ProblemBody -> encode (problemBody path e)
        EmptyBody -> ""
    , errHeaders = case e.body of
        ProblemBody -> [(hContentType, "application/problem+json")]
        EmptyBody -> []
    }
