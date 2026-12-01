-- | Turns an API in 'AppM' into a WAI application: JWT context, problem JSON
-- for every error, per request information for handlers.
module JHipster.Server
  ( application
  , newEnv
  , stdoutLogger
  ) where

import Control.Monad.Except (ExceptT (..))
import Control.Monad.Logger (runNoLoggingT)
import Data.Pool (Pool)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Data.Time (getCurrentTime)
import Data.Time.Format.ISO8601 (iso8601Show)
import Database.Persist.Postgresql (createPostgresqlPool)
import Database.Persist.Sql (SqlBackend)
import JHipster.Auth (jwtSettingsFor)
import JHipster.Config (Config (..))
import JHipster.Env (AppM, Env (..), Logger, RequestInfo (..), emptyRequestInfo, runAppM)
import JHipster.Error (AppError (..), httpProblem, internalError, notFound, toServerError, unreadable)
import JHipster.Static (staticApp)
import Network.HTTP.Types (ResponseHeaders, queryToQueryText, statusCode, statusMessage)
import Network.Wai (Middleware, Request, isSecure, mapResponseHeaders, pathInfo, queryString, rawPathInfo, requestHeaderHost, responseStatus)
import Servant
import Servant.Auth.Server (JWTSettings)
import Servant.Server.Internal.ServerError (responseServerError)
import System.IO (hFlush, stdout)
import UnliftIO.Exception (SomeException, catches, displayException)
import UnliftIO.Exception qualified as Exception

stdoutLogger :: Logger
stdoutLogger line = do
  now <- getCurrentTime
  TIO.putStrLn (T.pack (iso8601Show now) <> " " <> line)
  hFlush stdout

newEnv :: Config -> Logger -> IO Env
newEnv config logger = do
  pool <- newPool config
  pure Env{config, pool, jwtSettings = jwtSettingsFor config.jwtSecret, logger, request = emptyRequestInfo}

newPool :: Config -> IO (Pool SqlBackend)
newPool config = runNoLoggingT (createPostgresqlPool (TE.encodeUtf8 config.databaseUrl) config.databasePoolSize)

requestInfo :: Request -> RequestInfo
requestInfo request =
  RequestInfo
    { path = requestPath request
    , baseUrl = scheme <> maybe "localhost" TE.decodeUtf8Lenient (requestHeaderHost request)
    , query = queryToQueryText (queryString request)
    }
 where
  scheme = if isSecure request then "https://" else "http://"

requestPath :: Request -> Text
requestPath = TE.decodeUtf8Lenient . rawPathInfo

type AppContext = '[ErrorFormatters, JWTSettings]

-- | Paths under @/api@ and @/management@ go to the API, everything else to
-- the built client. The API runs in a fresh 'Env' per request, so handlers
-- can read the request path for error bodies and pagination links.
application ::
  (HasServer api AppContext) =>
  Proxy api ->
  Env ->
  ServerT api AppM ->
  Application
application api env server request
  | isBackendPath (pathInfo request) =
      (securityHeaders noStore . problemResponses) (serveWithContext api context (hoistServerWithContext api (Proxy @AppContext) (toHandler requestEnv) server)) request
  | otherwise = securityHeaders [] (staticApp env.config.staticDir) request
 where
  requestEnv = env{request = requestInfo request}
  context = errorFormatters :. env.jwtSettings :. EmptyContext

-- | The response headers the reference backend sets through Spring Security.
securityHeaders :: ResponseHeaders -> Middleware
securityHeaders extra inner request send = inner request (send . mapResponseHeaders addMissing)
 where
  addMissing present = present <> filter ((`notElem` map fst present) . fst) (extra <> always)
  always =
    [ ("X-Content-Type-Options", "nosniff")
    , ("X-Frame-Options", "SAMEORIGIN")
    , ("Referrer-Policy", "strict-origin-when-cross-origin")
    , ("Content-Security-Policy", "default-src 'self'; frame-src 'self' data:; script-src 'self' 'unsafe-inline' 'unsafe-eval' https://storage.googleapis.com; style-src 'self' 'unsafe-inline'; img-src 'self' data:; font-src 'self' data:")
    , ("Permissions-Policy", "camera=(), fullscreen=(self), geolocation=(), gyroscope=(), magnetometer=(), microphone=(), midi=(), payment=(), sync-xhr=()")
    ]

-- | API responses are never cached.
noStore :: ResponseHeaders
noStore =
  [ ("Cache-Control", "no-cache, no-store, max-age=0, must-revalidate")
  , ("Pragma", "no-cache")
  , ("Expires", "0")
  ]

isBackendPath :: [Text] -> Bool
isBackendPath = \case
  (first : _) -> first `elem` ["api", "management"]
  [] -> False

-- | Servant answers a wrong method, an unsupported content type and an
-- unacceptable @Accept@ header without a body. They get problem JSON too.
problemResponses :: Middleware
problemResponses inner request send = inner request $ \response ->
  let status = responseStatus response
      code = statusCode status
      reason = TE.decodeUtf8Lenient (statusMessage status)
   in if code `elem` [405, 406, 415]
        then send (responseServerError (toServerError (requestPath request) (httpProblem code reason reason)))
        else send response

-- | Typed errors become problem JSON. Anything else is logged and answered
-- with a 500 that does not leak details.
toHandler :: Env -> AppM a -> Servant.Handler a
toHandler env action =
  Servant.Handler . ExceptT $
    (Right <$> runAppM env action)
      `catches` [ Exception.Handler (\(e :: AppError) -> pure (Left (render e)))
                , Exception.Handler (\(e :: ServerError) -> pure (Left e))
                , Exception.Handler
                    ( \(e :: SomeException) ->
                        if Exception.isAsyncException e
                          then Exception.throwIO e
                          else do
                            env.logger ("Unhandled error on " <> env.request.path <> ": " <> T.pack (displayException e))
                            pure (Left (render internalError))
                    )
                ]
 where
  render = toServerError env.request.path

errorFormatters :: ErrorFormatters
errorFormatters =
  defaultErrorFormatters
    { bodyParserErrorFormatter = \_ request _ -> problem request (unreadable "Failed to read request")
    , urlParseErrorFormatter = \_ request message -> problem request (unreadable ("Failed to convert path value: " <> T.pack message))
    , headerParseErrorFormatter = \_ request message -> problem request (unreadable (T.pack message))
    , notFoundErrorFormatter = (`problem` notFound)
    }
 where
  problem request = toServerError (requestPath request)
