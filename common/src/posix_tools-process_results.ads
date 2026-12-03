--  Preserve child termination information until a command chooses its policy.
package Posix_Tools.Process_Results
  with Pure,
       SPARK_Mode => On
is
   type Result_Kind is (Exited, Signalled, Not_Found, Not_Executable, Host_Error);
   --  Windows also reports full-width native codes through the host adapter.
   subtype Child_Exit_Code is Integer;

   type Outcome (Kind : Result_Kind := Exited) is record
      case Kind is
         when Exited =>
            Exit_Code : Child_Exit_Code := 0;
         when Signalled =>
            Signal_Number : Positive := 1;
         when Not_Found | Not_Executable | Host_Error =>
            null;
      end case;
   end record;

   function Started (Result : Outcome) return Boolean is
     (Result.Kind in Exited | Signalled);

   --  Compatibility mapping for commands that propagate a shell status.
   function Shell_Status (Result : Outcome) return Integer is
     (case Result.Kind is
         when Exited         => (if Result.Exit_Code in 0 .. 255 then Result.Exit_Code else 125),
         when Signalled      => 128 + Integer'Min (Result.Signal_Number, 127),
         when Not_Found      => 127,
         when Not_Executable => 126,
         when Host_Error     => 125)
     with Post => Shell_Status'Result in 0 .. 255;
end Posix_Tools.Process_Results;
