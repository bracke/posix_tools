with AUnit.Test_Fixtures;

--  Compatibility coverage for ripgrep options outside the original rg matrix.
package Rg_Compatibility_Tests is
   type Fixture is new AUnit.Test_Fixtures.Test_Fixture with null record;

   procedure Test_Extended_Options (T : in out Fixture);
end Rg_Compatibility_Tests;
