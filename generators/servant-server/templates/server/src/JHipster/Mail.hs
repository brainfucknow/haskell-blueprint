-- | Account mails. This version writes them to the log instead of sending
-- them, so the keys are available during development.
module JHipster.Mail
  ( sendActivationMail
  , sendCreationMail
  , sendPasswordResetMail
  ) where

import Control.Monad.Reader (asks)
import Data.Text (Text)
import JHipster.Config (Config (..))
import JHipster.Env (AppM, Env (..), logInfo)

sendActivationMail :: Text -> Text -> AppM ()
sendActivationMail = mail "activation" "/account/activate?key="

sendCreationMail :: Text -> Text -> AppM ()
sendCreationMail = mail "account creation" "/account/reset/finish?key="

sendPasswordResetMail :: Text -> Text -> AppM ()
sendPasswordResetMail = mail "password reset" "/account/reset/finish?key="

mail :: Text -> Text -> Text -> Text -> AppM ()
mail kind linkPath recipient key = do
  baseUrl <- asks (.config.mailBaseUrl)
  logInfo ("Mail not sent (" <> kind <> ") to " <> recipient <> ": " <> baseUrl <> linkPath <> key)
