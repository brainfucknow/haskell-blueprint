module JHipster.PaginationSpec (spec) where

import JHipster.Env (RequestInfo (..))
import JHipster.Pagination
import Test.Hspec

info :: RequestInfo
info = RequestInfo{path = "/api/employees", baseUrl = "http://localhost:8080", query = [("sort", Just "id,asc"), ("page", Just "1"), ("size", Just "2")]}

spec :: Spec
spec = describe "JHipster.Pagination" $ do
  describe "pageRequest" $ do
    it "defaults to the first page of 20" $
      pageRequest Nothing Nothing `shouldBe` PageRequest 0 20

    it "falls back to the defaults on values that are not usable" $ do
      pageRequest (Just "abc") (Just "xyz") `shouldBe` PageRequest 0 20
      pageRequest (Just "-1") (Just "0") `shouldBe` PageRequest 0 20

    it "caps the page size at 2000" $
      pageRequest (Just "3") (Just "5000") `shouldBe` PageRequest 3 2000

  describe "parseSort" $ do
    it "reads property and direction" $
      parseSort ["name,desc"] `shouldBe` [Sort "name" Descending]

    it "defaults to ascending" $
      parseSort ["name", "id,asc"] `shouldBe` [Sort "name" Ascending, Sort "id" Ascending]

    it "keeps relationship paths" $
      parseSort ["department.name,desc"] `shouldBe` [Sort "department.name" Descending]

  describe "linkHeader" $ do
    it "lists next, prev, last and first with the other parameters in front" $
      linkHeader info (PageRequest 1 2) 31
        `shouldBe` "<http://localhost:8080/api/employees?sort=id%2Casc&page=2&size=2>; rel=\"next\",\
                   \<http://localhost:8080/api/employees?sort=id%2Casc&page=0&size=2>; rel=\"prev\",\
                   \<http://localhost:8080/api/employees?sort=id%2Casc&page=15&size=2>; rel=\"last\",\
                   \<http://localhost:8080/api/employees?sort=id%2Casc&page=0&size=2>; rel=\"first\""

    it "has no next on the last page and no prev on the first" $
      linkHeader info{query = []} (PageRequest 0 20) 2
        `shouldBe` "<http://localhost:8080/api/employees?page=0&size=20>; rel=\"last\",\
                   \<http://localhost:8080/api/employees?page=0&size=20>; rel=\"first\""

    it "points prev at the page before a page past the end" $
      linkHeader info{query = []} (PageRequest 9999 2) 31
        `shouldBe` "<http://localhost:8080/api/employees?page=9998&size=2>; rel=\"prev\",\
                   \<http://localhost:8080/api/employees?page=15&size=2>; rel=\"last\",\
                   \<http://localhost:8080/api/employees?page=0&size=2>; rel=\"first\""
