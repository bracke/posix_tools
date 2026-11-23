with Ada.Command_Line;
with GNAT.OS_Lib;
with Posix_Tools.Host_Adapters.Host;
with Posix_Tools.Host_Adapters.Streams;
with Posix_Tools.Version;

package body Posix_Tools.Process_Entry is
   use type Posix_Tools.Host_Adapters.Host.Host_Kind;

   function Is_Help_Request return Boolean is
   begin
      return Ada.Command_Line.Argument_Count = 1
        and then Ada.Command_Line.Argument (1) = "--help";
   end Is_Help_Request;

   function Is_Identity_Request return Boolean is
   begin
      return Ada.Command_Line.Argument_Count = 1
        and then Ada.Command_Line.Argument (1) = "--posix-tools-identify";
   end Is_Identity_Request;

   function Write_Line (Text : String) return Boolean is
      Ok : Boolean;
   begin
      Posix_Tools.Host_Adapters.Streams.Write_Standard_Output_Line (Text, Ok);
      return Ok;
   end Write_Line;

   function Write_Plain_Help (Command : String) return Boolean is
   begin
      return
        Write_Line ("Usage: " & Command & " [OPTION]... [OPERAND]...")
        and then Write_Line ("Ada implementation in the posix-tools package.")
        and then Write_Line ("Options:")
        and then Write_Line ("  --help     display this help and exit")
        and then Write_Line
          ("  --version  display version information and exit");
   end Write_Plain_Help;

   function Write_Identity (Command : String) return Boolean is
      Ok : constant Boolean :=
        Write_Line ("schema=1")
        and then Write_Line ("project=" & Posix_Tools.Version.Project_Name)
        and then Write_Line ("command=" & Command)
        and then Write_Line ("version=" & Posix_Tools.Version.Version_String);
   begin
      if Ok then
         Set_Exit_Status (0);
      end if;

      return Ok;
   end Write_Identity;

   procedure Set_Exit_Status (Status : Integer) is
   begin
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Exit_Status (Status));
   end Set_Exit_Status;

   procedure Complete
     (Status    : Integer;
      Immediate : Boolean := False) is
   begin
      if Immediate
        or else Posix_Tools.Host_Adapters.Host.Current
                  = Posix_Tools.Host_Adapters.Host.Windows
      then
         GNAT.OS_Lib.OS_Exit (Status);
      else
         Set_Exit_Status (Status);
      end if;
   end Complete;
end Posix_Tools.Process_Entry;
