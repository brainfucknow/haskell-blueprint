-- | Bean validation in applicative style. Errors of all fields are collected
-- and reported together, with the Hibernate Validator default messages the
-- reference application produces.
module JHipster.Validation
  ( Rule
  , Validation
  , atLeast
  , atMost
  , byteSize
  , check
  , fieldError
  , matches
  , required
  , runValidation
  , size
  ) where

import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Foldable (traverse_)
import Data.Maybe (mapMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import JHipster.Error (AppError, FieldError (..), validationFailed)
import Text.Regex.PCRE (Regex, makeRegexOptsM, matchTest)
import Text.Regex.PCRE.String (compUTF8, execBlank)

-- | Field name and message.
type Violation = (Text, Text)

newtype Validation a = Validation (Either [Violation] a)
  deriving (Functor)

instance Applicative Validation where
  pure = Validation . Right
  Validation (Left a) <*> Validation (Left b) = Validation (Left (a <> b))
  Validation (Left a) <*> Validation (Right _) = Validation (Left a)
  Validation (Right _) <*> Validation (Left b) = Validation (Left b)
  Validation (Right f) <*> Validation (Right x) = Validation (Right (f x))

-- | Returns the violation message when the value breaks the rule.
type Rule a = a -> Maybe Text

runValidation :: Text -> Validation a -> Either AppError a
runValidation objectName (Validation result) = case result of
  Right value -> Right value
  Left violations ->
    Left (validationFailed [FieldError{objectName, field, message} | (field, message) <- violations])

fieldError :: Text -> Text -> Validation a
fieldError field message = Validation (Left [(field, message)])

-- | An optional value. Rules only apply when it is present.
check :: Text -> [Rule a] -> Maybe a -> Validation (Maybe a)
check field rules value =
  value <$ traverse_ (traverse_ (fieldError field) . violations) value
 where
  violations present = mapMaybe (\rule -> rule present) rules

required :: Text -> [Rule a] -> Maybe a -> Validation a
required field rules = \case
  Nothing -> fieldError field "must not be null"
  Just value -> value <$ check field rules (Just value)

between :: Int -> Int -> Int -> Maybe Text
between lower upper actual
  | actual < lower || actual > upper =
      Just ("size must be between " <> T.pack (show lower) <> " and " <> T.pack (show upper))
  | otherwise = Nothing

-- | @minlength@ and @maxlength@. A missing bound is @0@ or 'maxBound' of a
-- Java @int@.
size :: Int -> Int -> Rule Text
size lower upper = between lower upper . T.length

-- | @minbytes@ and @maxbytes@.
byteSize :: Int -> Int -> Rule ByteString
byteSize lower upper = between lower upper . BS.length

-- | @min@. The second argument is the bound as written in the model.
atLeast :: (Ord a) => a -> Text -> Rule a
atLeast bound shown value
  | value < bound = Just ("must be greater than or equal to " <> shown)
  | otherwise = Nothing

-- | @max@.
atMost :: (Ord a) => a -> Text -> Rule a
atMost bound shown value
  | value > bound = Just ("must be less than or equal to " <> shown)
  | otherwise = Nothing

-- | @pattern@. The whole value has to match, as with Java's @Pattern@. A
-- pattern PCRE cannot compile rejects every value.
matches :: Text -> Rule Text
matches regex value
  | matched = Nothing
  | otherwise = Just ("must match \"" <> regex <> "\"")
 where
  compiled :: Maybe Regex
  compiled = makeRegexOptsM compUTF8 execBlank ("\\A(?:" <> T.unpack regex <> ")\\z")
  matched = maybe False (`matchTest` T.unpack value) compiled
