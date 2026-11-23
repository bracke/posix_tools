with System;

--  Bounded scatter/gather output for immutable byte slices.
package Posix_Tools.Host_Adapters.Vectored_Output is
   Maximum_Slices : constant Positive := 512;

   type Output_Slice is record
      Address : System.Address := System.Null_Address;
      Length  : Natural := 0;
   end record;

   type Output_Slice_Array is array (Positive range <>) of Output_Slice;

   function Write_Standard_Output (Slices : Output_Slice_Array) return Boolean
     with Pre => Slices'Length <= Maximum_Slices;
end Posix_Tools.Host_Adapters.Vectored_Output;
