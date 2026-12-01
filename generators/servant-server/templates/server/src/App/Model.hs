{-# LANGUAGE FieldSelectors #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE QuasiQuotes #-}
{-# LANGUAGE TemplateHaskell #-}
{-# LANGUAGE TypeFamilies #-}
{-# LANGUAGE UndecidableInstances #-}
{-# OPTIONS_GHC -Wno-missing-export-lists -Wno-unused-imports #-}

-- | The Persistent schema. One file per entity under @models/@; the SQL
-- migrations under @migrations/@ create the matching tables.
module App.Model where

import Data.ByteString (ByteString)
import Data.Int (Int32, Int64)
import Data.Scientific (Scientific)
import Data.Text (Text)
import Data.Time (Day, TimeOfDay, UTCTime)
import Data.UUID (UUID)
import Database.Persist.Quasi (lowerCaseSettings)
import Database.Persist.TH (mkPersist, persistManyFileWith, share, sqlSettings)
import JHipster.Orphans ()
import JHipster.Types (Duration)

-- jhipster-needle-model-add-import - JHipster will add enum imports here

share
  [mkPersist sqlSettings]
  $( persistManyFileWith
       lowerCaseSettings
       [ "models/User.persistentmodels"
       -- jhipster-needle-model-add-file - JHipster will add entity model files here
       ]
   )
