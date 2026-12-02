-- | Account mails. This version does not deliver mail.
--
-- With the @dev@ or @test@ profile the mail is written to the log with its
-- link, so the keys are at hand during development. With any other profile
-- only the fact is logged: a log that carries usable activation and reset
-- keys would let its readers take over accounts.
module JHipster.Mail
  ( sendActivationMail
  , sendCreationMail
  , sendPasswordResetMail
  ) where

import Control.Monad.Reader (asks)
import Data.Text (Text)
import JHipster.Config (Config (..), isDevelopment)
import JHipster.Env (AppM, Env (..), logInfo)

sendActivationMail :: Text -> Text -> AppM ()
sendActivationMail = mail "activation" "/account/activate?key="

sendCreationMail :: Text -> Text -> AppM ()
sendCreationMail = mail "account creation" "/account/reset/finish?key="

sendPasswordResetMail :: Text -> Text -> AppM ()
sendPasswordResetMail = mail "password reset" "/account/reset/finish?key="

mail :: Text -> Text -> Text -> Text -> AppM ()
mail kind linkPath recipient key = do
  config <- asks (.config)
  logInfo $
    if isDevelopment config
      then "Mail not sent (" <> kind <> ") to " <> recipient <> ": " <> config.mailBaseUrl <> linkPath <> key
      else "Mail not sent (" <> kind <> "): mail delivery is not configured"
