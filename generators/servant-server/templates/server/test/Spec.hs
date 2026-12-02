module Main (main) where

import App.Web.Rest.DepartmentSpec qualified
import App.Web.Rest.EmployeeSpec qualified
import App.Web.Rest.FieldSampleSpec qualified
import App.Web.Rest.PassportSpec qualified
import App.Web.Rest.ProjectSpec qualified
import App.Web.Rest.TaskSpec qualified
import App.Web.Rest.ValidatedSampleSpec qualified
import JHipster.AccountSpec qualified
import JHipster.ManagementSpec qualified
import JHipster.MigrationSpec qualified
import JHipster.PaginationSpec qualified
import JHipster.TypesSpec qualified
import JHipster.UserManagementSpec qualified
import JHipster.ValidationSpec qualified
import Test.Hspec (hspec)
import TestSupport (withTestContext)

-- jhipster-needle-spec-add-import - JHipster will add entity spec imports here

main :: IO ()
main = withTestContext $ \ctx -> hspec $ do
  JHipster.ValidationSpec.spec
  JHipster.TypesSpec.spec
  JHipster.PaginationSpec.spec
  JHipster.MigrationSpec.spec ctx
  JHipster.ManagementSpec.spec ctx
  JHipster.AccountSpec.spec ctx
  JHipster.UserManagementSpec.spec ctx
  App.Web.Rest.FieldSampleSpec.spec ctx
  App.Web.Rest.ValidatedSampleSpec.spec ctx
  App.Web.Rest.DepartmentSpec.spec ctx
  App.Web.Rest.EmployeeSpec.spec ctx
  App.Web.Rest.PassportSpec.spec ctx
  App.Web.Rest.ProjectSpec.spec ctx
  App.Web.Rest.TaskSpec.spec ctx

-- jhipster-needle-spec-add-spec - JHipster will add entity specs here
