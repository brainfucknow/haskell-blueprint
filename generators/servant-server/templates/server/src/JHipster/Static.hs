-- | Serves the built client. Paths that are not files answer with
-- @index.html@ so client side routes survive a reload.
module JHipster.Static
  ( staticApp
  ) where

import Data.Text (Text)
import Data.Text qualified as T
import Network.HTTP.Types (hCacheControl, hContentType, methodGet, methodHead, status200, status404, status405)
import Network.Mime (defaultMimeLookup)
import Network.Wai (Application, pathInfo, requestMethod, responseFile, responseLBS)
import System.Directory (doesFileExist)
import System.FilePath ((</>))

staticApp :: FilePath -> Application
staticApp root request respond
  | requestMethod request `notElem` [methodGet, methodHead] = respond (responseLBS status405 [] "")
  | any unsafeSegment segments = serveIndex
  | otherwise = do
      let file = root </> T.unpack (T.intercalate "/" segments)
      exists <- if null segments then pure False else doesFileExist file
      if exists
        then respond (responseFile status200 [(hContentType, defaultMimeLookup (T.pack file))] file Nothing)
        else serveIndex
 where
  segments = filter (not . T.null) (pathInfo request)
  serveIndex = do
    let index = root </> "index.html"
    exists <- doesFileExist index
    respond $
      if exists
        then responseFile status200 [(hContentType, "text/html"), (hCacheControl, "no-cache")] index Nothing
        else responseLBS status404 [(hContentType, "text/plain")] "The client is not built. Run: npm run webapp:build"

unsafeSegment :: Text -> Bool
unsafeSegment segment = segment `elem` [".", ".."] || T.any (`elem` ['/', '\\', '\0']) segment
