with AUnit.Test_Fixtures;

--  Policies shared by direct, collected, and transformed search inputs.
package Rg_Execution_Tests is
   type Fixture is new AUnit.Test_Fixtures.Test_Fixture with null record;

   procedure Test_Discovery_Policy (T : in out Fixture);
   procedure Test_Configuration_Context (T : in out Fixture);
   procedure Test_Result_Interactions (T : in out Fixture);
   procedure Test_Diagnostic_Policy (T : in out Fixture);
   procedure Test_Temporary_Ownership (T : in out Fixture);
end Rg_Execution_Tests;
