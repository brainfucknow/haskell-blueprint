module JHipster.TypesSpec (spec) where

import Data.Aeson (Value (..), decode, eitherDecode, encode, object, (.=))
import Data.Either (isLeft)
import JHipster.Types
import Test.Hspec

spec :: Spec
spec = describe "JHipster.Types" $ do
  describe "Duration" $ do
    it "renders hours, minutes and seconds like java.time.Duration" $ do
      durationToText (Duration 5400000000000) `shouldBe` "PT1H30M"
      durationToText (Duration 0) `shouldBe` "PT0S"
      durationToText (Duration 86400500000000) `shouldBe` "PT24H0.5S"

    it "parses ISO-8601 durations" $ do
      durationFromText "PT1H30M" `shouldBe` Just (Duration 5400000000000)
      durationFromText "P1DT0.5S" `shouldBe` Just (Duration 86400500000000)
      durationFromText "PT15M" `shouldBe` Just (Duration 900000000000)

    it "rejects text that is not a duration" $ do
      durationFromText "90 minutes" `shouldBe` Nothing
      durationFromText "P" `shouldBe` Nothing
      durationFromText "PT" `shouldBe` Nothing

    it "reads a JSON number as seconds" $
      decode "5400" `shouldBe` Just (Duration 5400000000000)

  describe "Base64" $ do
    it "round trips bytes" $
      decode (encode (Base64 "hello")) `shouldBe` Just (Base64 "hello")

    it "rejects text that is not base64" $
      (eitherDecode "\"!!!\"" :: Either String Base64) `shouldSatisfy` isLeft

  describe "Decimal" $ do
    it "keeps every digit" $
      decode (encode (Decimal 1234567890123456.78)) `shouldBe` Just (Decimal 1234567890123456.78)

    it "rejects exponents no numeric column can hold" $
      (eitherDecode "1e100000" :: Either String Decimal) `shouldSatisfy` isLeft

  describe "Ref" $ do
    it "reads only the id of a nested object" $
      decode "{\"id\":7,\"name\":\"ignored\"}" `shouldBe` Just (ref 7)

    it "writes the id next to the fields it carries" $
      encode (refWith 7 ["name" .= String "x"]) `shouldBe` encode (object ["id" .= (7 :: Int), "name" .= String "x"])

    it "rejects an object without id" $
      (eitherDecode "{\"name\":\"x\"}" :: Either String Ref) `shouldSatisfy` isLeft

    it "can be reduced to chosen fields" $
      pickRef ["login"] (refWith 1 ["login" .= String "admin", "email" .= String "a@b"])
        `shouldBe` refWith 1 ["login" .= String "admin"]
