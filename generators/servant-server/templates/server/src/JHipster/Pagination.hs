-- | Page requests, sort parameters and the @X-Total-Count@ and @Link@ headers.
module JHipster.Pagination
  ( Direction (..)
  , Page (..)
  , PageParam
  , PageRequest (..)
  , Paged
  , SizeParam
  , Sort (..)
  , SortParams
  , linkHeader
  , order
  , pageOffset
  , paged
  , pageRequest
  , parseSort
  , resolveSort
  ) where

import Control.Monad.Reader (asks)
import Data.ByteString.Builder (toLazyByteString)
import Data.ByteString.Lazy qualified as LBS
import Data.Int (Int64)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.Read qualified as TR
import Database.Esqueleto.Experimental (OrderBy, PersistField, SqlExpr, Value, asc, desc)
import JHipster.Env (AppM, Env (..), RequestInfo (..))
import JHipster.Error (AppError, httpProblem)
import Network.HTTP.Types.URI (encodePathSegmentsRelative)
import Servant (Header, Headers, QueryParam, QueryParams, addHeader)

-- | @page@ and @size@ are read as text: the reference falls back to the
-- defaults on values that are not numbers instead of rejecting the request.
type PageParam = QueryParam "page" Text

type SizeParam = QueryParam "size" Text

type SortParams = QueryParams "sort" Text

type Paged a = Headers '[Header "X-Total-Count" Int64, Header "Link" Text] a

data PageRequest = PageRequest
  { page :: Int64
  , size :: Int64
  }
  deriving (Eq, Show)

data Page a = Page
  { items :: [a]
  , total :: Int64
  }
  deriving (Eq, Show, Functor)

data Direction = Ascending | Descending
  deriving (Eq, Show)

data Sort = Sort
  { property :: Text
  , direction :: Direction
  }
  deriving (Eq, Show)

defaultPageSize, maxPageSize :: Int64
defaultPageSize = 20
maxPageSize = 2000

pageRequest :: Maybe Text -> Maybe Text -> PageRequest
pageRequest rawPage rawSize =
  PageRequest
    { page = case rawPage >>= readInt of
        Just number | number >= 0 -> number
        _ -> 0
    , size = case rawSize >>= readInt of
        Just number | number >= 1 -> min number maxPageSize
        _ -> defaultPageSize
    }
 where
  readInt text = case TR.signed TR.decimal text of
    Right (number, rest) | T.null rest -> Just number
    _ -> Nothing

pageOffset :: PageRequest -> Int64
pageOffset request = request.page * request.size

-- | @sort=name,desc@. The direction defaults to ascending.
parseSort :: [Text] -> [Sort]
parseSort = concatMap parseOne
 where
  parseOne raw = case filter (not . T.null) (map T.strip (T.splitOn "," raw)) of
    [] -> []
    parts -> case reverse parts of
      (lastPart : properties@(_ : _))
        | T.toLower lastPart == "desc" -> map (`Sort` Descending) (reverse properties)
        | T.toLower lastPart == "asc" -> map (`Sort` Ascending) (reverse properties)
      _ -> map (`Sort` Ascending) parts

-- | Maps sort properties to whatever the repository orders by. An unknown
-- property is a client error.
resolveSort :: Text -> (Text -> Maybe (Direction -> a)) -> [Sort] -> Either AppError [a]
resolveSort entityName resolve = traverse resolveOne
 where
  resolveOne sort = case resolve sort.property of
    Just column -> Right (column sort.direction)
    Nothing -> Left (httpProblem 400 "Bad Request" ("Unknown sort property " <> sort.property <> " of " <> entityName))

order :: (PersistField a) => SqlExpr (Value a) -> Direction -> SqlExpr OrderBy
order column = \case
  Ascending -> asc column
  Descending -> desc column

-- | Adds the pagination headers, taking the URL from the current request.
paged :: PageRequest -> Page a -> AppM (Paged [a])
paged request result = do
  info <- asks (.request)
  pure (addHeader result.total (addHeader (linkHeader info request result.total) result.items))

-- | @next@ and @prev@ when they exist, then @last@ and @first@. Other query
-- parameters are kept, @page@ and @size@ go last.
linkHeader :: RequestInfo -> PageRequest -> Int64 -> Text
linkHeader info request total =
  T.intercalate "," $
    [link (request.page + 1) "next" | request.page < lastPage]
      <> [link (request.page - 1) "prev" | request.page > 0]
      <> [link lastPage "last", link 0 "first"]
 where
  pageSize = max 1 request.size
  totalPages = (total + pageSize - 1) `div` pageSize
  lastPage = max 0 (totalPages - 1)
  others = [encodeParam name value | (name, value) <- info.query, name /= "page", name /= "size"]
  link number rel =
    let params = others <> ["page=" <> showText number, "size=" <> showText request.size]
     in "<" <> info.baseUrl <> info.path <> "?" <> T.intercalate "&" params <> ">; rel=\"" <> rel <> "\""
  encodeParam name value = encodeComponent name <> maybe "" (("=" <>) . encodeComponent) value
  showText = T.pack . show

encodeComponent :: Text -> Text
encodeComponent text =
  T.replace "," "%2C" (TE.decodeUtf8Lenient (LBS.toStrict (toLazyByteString (encodePathSegmentsRelative [text]))))
