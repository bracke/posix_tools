procedure Terminate_Test (Sig : Interfaces.C.int) is
   pragma Unreferenced (Sig);
   procedure Quit (Code : Interfaces.C.int) with Import, Convention => C, External_Name => "_exit", No_Return;
begin
   Quit (23);
end Terminate_Test;
