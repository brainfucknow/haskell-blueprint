module JHipster.ValidationSpec (spec) where

import Data.Text (Text)
import JHipster.Error (AppError (..), FieldError (..))
import JHipster.Validation
import Test.Hspec

messages :: Validation a -> [(Text, Text)]
messages validation = case runValidation "sample" validation of
  Right _ -> []
  Left e -> [(violation.field, violation.message) | violation <- e.fieldErrors]

spec :: Spec
spec = describe "JHipster.Validation" $ do
  it "reports a missing required value" $
    messages (required "name" [] (Nothing :: Maybe Text)) `shouldBe` [("name", "must not be null")]

  it "accepts an absent optional value whatever the rules" $
    messages (check "name" [size 3 5] Nothing) `shouldBe` []

  it "reports sizes with both bounds" $
    messages (check "name" [size 3 10] (Just "ab")) `shouldBe` [("name", "size must be between 3 and 10")]

  it "reports numeric bounds as written in the model" $ do
    messages (check "age" [atLeast (1 :: Int) "1"] (Just 0)) `shouldBe` [("age", "must be greater than or equal to 1")]
    messages (check "age" [atMost (100 :: Int) "100"] (Just 101)) `shouldBe` [("age", "must be less than or equal to 100")]

  it "matches patterns against the whole value" $ do
    messages (check "code" [matches "[A-Z]+"] (Just "ABC")) `shouldBe` []
    messages (check "code" [matches "[A-Z]+"] (Just "ABCd")) `shouldBe` [("code", "must match \"[A-Z]+\"")]

  it "understands the escapes Java patterns use" $ do
    messages (check "email" [matches "^[^@\\s]+@[^@\\s]+$"] (Just "a@b")) `shouldBe` []
    messages (check "email" [matches "^[^@\\s]+@[^@\\s]+$"] (Just "a b@c")) `shouldNotBe` []
    messages (check "digits" [matches "\\d{3}"] (Just "123")) `shouldBe` []

  it "checks byte sizes" $
    messages (check "blob" [byteSize 1 2] (Just "abc")) `shouldBe` [("blob", "size must be between 1 and 2")]

  it "collects the violations of every field" $
    messages ((,) <$> required "a" [] (Nothing :: Maybe Int) <*> required "b" [] (Nothing :: Maybe Int))
      `shouldBe` [("a", "must not be null"), ("b", "must not be null")]

  it "names the object in every field error" $
    case runValidation "department" (required "name" [] (Nothing :: Maybe Text)) of
      Left e -> map (.objectName) e.fieldErrors `shouldBe` ["department"]
      Right _ -> expectationFailure "expected a validation error"
