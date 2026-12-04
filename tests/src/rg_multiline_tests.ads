with AUnit.Test_Fixtures;

--  Bounded multiline matching and rendering for rg.
package Rg_Multiline_Tests is
   type Fixture is new AUnit.Test_Fixtures.Test_Fixture with null record;

   procedure Test_Multiline_Search (T : in out Fixture);
   procedure Test_Match_Progression (T : in out Fixture);
   procedure Test_Record_Endings (T : in out Fixture);
   procedure Test_Null_Anchor_Scope (T : in out Fixture);
   procedure Test_Multiline_Existence (T : in out Fixture);
   procedure Test_Multiline_Inversion (T : in out Fixture);
   procedure Test_Multiline_Storage (T : in out Fixture);
   procedure Test_Capped_Match_Work (T : in out Fixture);
   procedure Test_Late_Binary_Data (T : in out Fixture);
   procedure Test_Count_Policy (T : in out Fixture);
   procedure Test_Multiline_Limits (T : in out Fixture);
end Rg_Multiline_Tests;
