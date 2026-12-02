with Posix_Tools.Commands.Contexts;

--  Structured diagnostic logging for rg's compatibility-level debug output.
package Posix_Tools.Commands.Rg.Diagnostics is
   type Log_Level is (Logging_Off, Debug_Logging, Trace_Logging);

   function Debug_Enabled (Configured : Log_Level) return Boolean is
     (Configured >= Debug_Logging);
   function Trace_Enabled (Configured : Log_Level) return Boolean is
     (Configured >= Trace_Logging);

   function Localized
     (Context : Posix_Tools.Commands.Contexts.Context'Class;
      Message : String) return String;

   procedure Error_Line
     (Context : in out Posix_Tools.Commands.Contexts.Context'Class;
      Message : String);

   type Error_Kind is (Input_Error, Ignore_Error, Match_Error, Resource_Error, Output_Error);
   type Error_Policy is record
      Input_Messages  : Boolean := True;
      Ignore_Messages : Boolean := True;
   end record;

   --  Suppression follows the error category, independently of its wording
   --  and translation. Reporting never changes the caller's failure status.
   procedure Report_Error
     (Context  : in out Posix_Tools.Commands.Contexts.Context'Class;
      Kind     : Error_Kind;
      Message  : String;
      Policy   : Error_Policy);

   procedure Debug
     (Context    : in out Posix_Tools.Commands.Contexts.Context'Class;
      Configured : Log_Level;
      Component  : String;
      Message    : String);

   procedure Trace
     (Context    : in out Posix_Tools.Commands.Contexts.Context'Class;
      Configured : Log_Level;
      Component  : String;
      Message    : String);
end Posix_Tools.Commands.Rg.Diagnostics;
