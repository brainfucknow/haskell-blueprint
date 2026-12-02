-- | Wire and column types the JDL field types map to, where a plain Haskell
-- type is not enough.
module JHipster.Types
  ( Base64 (..)
  , Decimal (..)
  , Duration (..)
  , Ref (..)
  , durationFromText
  , fromBase64
  , fromDecimal
  , durationToText
  , ref
  , refWith
  , refKey
  , pickRef
  ) where

import Control.Applicative (optional, (<|>))
import Data.Aeson (FromJSON (..), ToJSON (..), Value (..), withObject, withText, (.:))
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap (KeyMap)
import Data.Aeson.KeyMap qualified as KeyMap
import Data.Aeson.Types (Pair)
import Data.Attoparsec.Text qualified as P
import Data.ByteString (ByteString)
import Data.ByteString.Base64 qualified as B64
import Data.Char (digitToInt, isDigit)
import Data.Int (Int64)
import Data.Maybe (fromMaybe)
import Data.Scientific (Scientific, base10Exponent, toBoundedInteger)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Database.Persist.Sql (PersistField (..), PersistFieldSql (..), SqlType (..), ToBackendKey, toSqlKey)
import Database.Persist.Sql qualified as Sql

-- | A @Blob@ on the wire: standard base64 in a JSON string.
newtype Base64 = Base64 {bytes :: ByteString}
  deriving (Eq, Show)

fromBase64 :: Base64 -> ByteString
fromBase64 (Base64 raw) = raw

instance ToJSON Base64 where
  toJSON (Base64 raw) = String (TE.decodeLatin1 (B64.encode raw))

instance FromJSON Base64 where
  parseJSON = withText "base64" $ \text ->
    either (const (fail "invalid base64")) (pure . Base64) (B64.decode (TE.encodeUtf8 text))

-- | A @BigDecimal@ on the wire. Exponents far outside what a @numeric@ column
-- holds are rejected before they can be expanded.
newtype Decimal = Decimal {number :: Scientific}
  deriving (Eq, Show)

fromDecimal :: Decimal -> Scientific
fromDecimal (Decimal value) = value

instance ToJSON Decimal where
  toJSON (Decimal value) = Number value

instance FromJSON Decimal where
  parseJSON value = do
    parsed <- parseJSON value
    if abs (base10Exponent parsed) > 100
      then fail "decimal exponent out of range"
      else pure (Decimal parsed)

-- | A JDL @Duration@, in nanoseconds. ISO-8601 on the wire (@PT1H30M@),
-- @bigint@ nanoseconds in the database.
newtype Duration = Duration {nanoseconds :: Int64}
  deriving (Eq, Ord, Show)

instance ToJSON Duration where
  toJSON = String . durationToText

instance FromJSON Duration where
  parseJSON = \case
    String text -> maybe (fail "invalid ISO-8601 duration") pure (durationFromText text)
    Number seconds -> maybe (fail "duration out of range") (pure . Duration) (toBoundedInteger (seconds * 1e9))
    _ -> fail "expected an ISO-8601 duration"

instance PersistField Duration where
  toPersistValue (Duration nanos) = toPersistValue nanos
  fromPersistValue = fmap Duration . fromPersistValue

instance PersistFieldSql Duration where
  sqlType _ = SqlInt64

-- | Renders like @java.time.Duration.toString@: hours, minutes and seconds
-- only, @PT0S@ for zero.
durationToText :: Duration -> Text
durationToText (Duration total)
  | total == 0 = "PT0S"
  | otherwise = "PT" <> part hours "H" <> part minutes "M" <> secondsPart
 where
  nanosPerSecond = 1000000000 :: Integer
  (wholeSeconds, nanos) = toInteger total `quotRem` nanosPerSecond
  (hours, afterHours) = wholeSeconds `quotRem` 3600
  (minutes, seconds) = afterHours `quotRem` 60
  part amount unit = if amount == 0 then "" else T.pack (show amount) <> unit
  secondsPart
    | seconds == 0 && nanos == 0 = ""
    | nanos == 0 = T.pack (show seconds) <> "S"
    | otherwise = sign <> T.pack (show (abs seconds)) <> "." <> fraction <> "S"
  sign = if total < 0 then "-" else ""
  fraction = T.dropWhileEnd (== '0') (T.justifyRight 9 '0' (T.pack (show (abs nanos))))

-- | Parses @PnDTnHnMn.nS@ with an optional leading sign.
durationFromText :: Text -> Maybe Duration
durationFromText input = either (const Nothing) Just (P.parseOnly (parser <* P.endOfInput) input) >>= bounded
 where
  bounded :: Integer -> Maybe Duration
  bounded nanos
    | nanos >= toInteger (minBound :: Int64) && nanos <= toInteger (maxBound :: Int64) = Just (Duration (fromInteger nanos))
    | otherwise = Nothing
  parser = do
    negative <- P.option False (True <$ P.char '-' <|> False <$ P.char '+')
    _ <- P.satisfy (P.inClass "Pp")
    days <- optional (component "Dd")
    timeParts <- optional $ do
      _ <- P.satisfy (P.inClass "Tt")
      hours <- optional (component "Hh")
      minutes <- optional (component "Mm")
      seconds <- optional secondsComponent
      case (hours, minutes, seconds) of
        (Nothing, Nothing, Nothing) -> fail "empty time section"
        _ -> pure (maybe 0 (* 3600) hours * nanosPerSecond + maybe 0 (* 60) minutes * nanosPerSecond + fromMaybe 0 seconds)
    case (days, timeParts) of
      (Nothing, Nothing) -> fail "empty duration"
      _ -> do
        let total = maybe 0 (* 86400) days * nanosPerSecond + fromMaybe 0 timeParts
        pure (if negative then negate total else total)
  nanosPerSecond = 1000000000 :: Integer
  component units = signed digits <* P.satisfy (P.inClass units)
  -- Seconds with up to nine fraction digits, as nanoseconds. No exponent
  -- notation: a library parser would expand @1e1000000000@ in memory.
  secondsComponent = do
    sign <- signOf
    whole <- digits
    fraction <- P.option "" (P.char '.' *> P.takeWhile1 isDigit)
    _ <- P.satisfy (P.inClass "Ss")
    if T.length fraction > 9
      then fail "more than nine fraction digits"
      else pure (sign * (whole * nanosPerSecond + readDigits (T.justifyLeft 9 '0' fraction)))
  signed number = (*) <$> signOf <*> number
  signOf = P.option 1 ((-1) <$ P.char '-' <|> 1 <$ P.char '+') :: P.Parser Integer
  -- At most 18 digits, which covers every value an Int64 of nanoseconds holds.
  digits = do
    text <- P.takeWhile1 isDigit
    if T.length text > 18 then fail "too many digits" else pure (readDigits text)
  readDigits = T.foldl' (\total digit -> total * 10 + toInteger (digitToInt digit)) 0

-- | A related row inside another entity's JSON. Only @id@ is read from
-- requests. Responses carry the fields the owning entity chose to show.
data Ref = Ref
  { id :: Int64
  , fields :: KeyMap Value
  }
  deriving (Eq, Show)

instance FromJSON Ref where
  parseJSON = withObject "reference" $ \o -> (`Ref` KeyMap.empty) <$> o .: "id"

instance ToJSON Ref where
  toJSON r = Object (KeyMap.insert "id" (toJSON r.id) r.fields)

ref :: Int64 -> Ref
ref key = Ref key KeyMap.empty

refWith :: Int64 -> [Pair] -> Ref
refWith key = Ref key . KeyMap.fromList

refKey :: (ToBackendKey Sql.SqlBackend record) => Ref -> Sql.Key record
refKey r = toSqlKey r.id

-- | Keeps @id@ and the named fields, as a DTO mapper does.
pickRef :: [Text] -> Ref -> Ref
pickRef names r = r{fields = KeyMap.filterWithKey (\key _ -> Key.toText key `elem` names) r.fields}
