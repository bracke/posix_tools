with Posix_Tools.Process_Results;

package Posix_Tools.Exit_Status
  with SPARK_Mode => On
is
   pragma Pure;

   type Code is new Integer range 0 .. 255;

   Success               : constant Code := 0;
   Operational_Failure   : constant Code := 1;
   Invalid_Usage         : constant Code := 2;
   Internal_Failure      : constant Code := 125;
   Utility_Cannot_Invoke : constant Code := 126;
   Utility_Not_Found     : constant Code := 127;

   Xargs_Utility_Failed         : constant Code := 123;
   Xargs_Utility_Requested_Stop : constant Code := 124;

   --  cmp: the files differ is 1, trouble, a file it could not read or
   --  output it could not write, is this.
   Cmp_Trouble : constant Code := 2;

   --  tty: standard input not a terminal is 1; an error, such as output it
   --  could not write, is this.
   Tty_Error : constant Code := 2;

   --  expr: a null or zero result is 1, an invalid expression 2 and any
   --  other error, such as output it could not write, this.
   Expr_Error : constant Code := 3;

   function Classify_Xargs_Status (Result : Posix_Tools.Process_Results.Outcome) return Code is
     (case Result.Kind is
         when Posix_Tools.Process_Results.Not_Found => Utility_Not_Found,
         when Posix_Tools.Process_Results.Not_Executable => Utility_Cannot_Invoke,
         when Posix_Tools.Process_Results.Host_Error | Posix_Tools.Process_Results.Signalled => Internal_Failure,
         when Posix_Tools.Process_Results.Exited =>
           (if Result.Exit_Code = 0 then Success
            elsif Result.Exit_Code = 255 then Xargs_Utility_Requested_Stop
            else Xargs_Utility_Failed));
end Posix_Tools.Exit_Status;
