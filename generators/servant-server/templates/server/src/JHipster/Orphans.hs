{-# OPTIONS_GHC -Wno-orphans #-}

-- | Persistent instances for column types Persistent does not cover itself.
module JHipster.Orphans () where

import Data.Scientific (Scientific, fromFloatDigits, fromRationalRepetendLimited)
import Data.Text (Text)
import Data.Text qualified as T
import Data.UUID (UUID)
import Data.UUID qualified as UUID
import Database.Persist.Sql (LiteralType (..), PersistField (..), PersistFieldSql (..), PersistValue (..), SqlType (..))

-- | @BigDecimal@, a @numeric@ column.
instance PersistField Scientific where
  toPersistValue = PersistRational . toRational
  fromPersistValue = \case
    PersistRational ratio -> case fromRationalRepetendLimited 64 ratio of
      Right (value, Nothing) -> Right value
      _ -> Left "numeric value has no finite decimal expansion"
    PersistInt64 whole -> Right (fromIntegral whole)
    PersistDouble double -> Right (fromFloatDigits double)
    other -> Left (unexpected "numeric" other)

instance PersistFieldSql Scientific where
  sqlType _ = SqlNumeric 21 2

-- | @Float@, a @real@ column.
instance PersistField Float where
  toPersistValue = PersistDouble . realToFrac
  fromPersistValue = \case
    PersistDouble double -> Right (realToFrac double)
    PersistRational ratio -> Right (fromRational ratio)
    PersistInt64 whole -> Right (fromIntegral whole)
    other -> Left (unexpected "real" other)

instance PersistFieldSql Float where
  sqlType _ = SqlReal

-- | @UUID@, a native @uuid@ column.
instance PersistField UUID where
  toPersistValue = PersistLiteral_ Escaped . UUID.toASCIIBytes
  fromPersistValue = \case
    PersistLiteral_ _ raw -> maybe (Left "invalid uuid") Right (UUID.fromASCIIBytes raw)
    PersistByteString raw -> maybe (Left "invalid uuid") Right (UUID.fromASCIIBytes raw)
    PersistText text -> maybe (Left "invalid uuid") Right (UUID.fromText text)
    other -> Left (unexpected "uuid" other)

instance PersistFieldSql UUID where
  sqlType _ = SqlOther "uuid"

unexpected :: Text -> PersistValue -> Text
unexpected column value = "expected " <> column <> ", got " <> T.pack (show value)
