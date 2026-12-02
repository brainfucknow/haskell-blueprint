-- | JSON and column encoding of JDL enums: the constructor name, as text.
--
-- > data Language = ENGLISH | SWEDISH
-- >   deriving stock (Bounded, Enum, Eq, Show)
-- >   deriving (FromJSON, ToJSON, PersistField, PersistFieldSql) via (JdlEnum Language)
module JHipster.Enum
  ( JdlEnum (..)
  , enumFromText
  , enumToText
  ) where

import Data.Aeson (FromJSON (..), ToJSON (..), withText)
import Data.List (find)
import Data.Text (Text)
import Data.Text qualified as T
import Database.Persist.Sql (PersistField (..), PersistFieldSql (..), PersistValue (..), SqlType (..))

newtype JdlEnum a = JdlEnum a

enumToText :: (Show a) => a -> Text
enumToText = T.pack . show

enumFromText :: (Bounded a, Enum a, Show a) => Text -> Maybe a
enumFromText text = find ((== text) . enumToText) [minBound .. maxBound]

instance (Show a) => ToJSON (JdlEnum a) where
  toJSON (JdlEnum value) = toJSON (enumToText value)

instance (Bounded a, Enum a, Show a) => FromJSON (JdlEnum a) where
  parseJSON = withText "enum" $ \text ->
    maybe (fail ("unknown enum value " <> T.unpack text)) (pure . JdlEnum) (enumFromText text)

instance (Bounded a, Enum a, Show a) => PersistField (JdlEnum a) where
  toPersistValue (JdlEnum value) = PersistText (enumToText value)
  fromPersistValue value = do
    text <- fromPersistValue value
    maybe (Left ("unknown enum value " <> text)) (Right . JdlEnum) (enumFromText text)

instance (Bounded a, Enum a, Show a) => PersistFieldSql (JdlEnum a) where
  sqlType _ = SqlString
