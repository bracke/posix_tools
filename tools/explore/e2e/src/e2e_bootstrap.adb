with Ada.Command_Line;
with Ada.Directories;
with Ada.Environment_Variables;
with Ada.Strings.Fixed;
with Ada.Streams.Stream_IO;
with GNAT.OS_Lib;

package body E2E_Bootstrap is
   use type GNAT.OS_Lib.String_Access;

   Crate_Root_Environment : constant String :=
     "POSIX_TOOLS_E2E_CRATE_ROOT";
   Run_Root_Environment : constant String := "POSIX_TOOLS_E2E_RUN_ROOT";

   function Required_Environment
     (Name, Description : String) return String;

   function Crate_Root return String is
     (Required_Environment (Crate_Root_Environment, "crate root"));

   function Explore_Binary return String is
     (GNAT.OS_Lib.Normalize_Pathname
        (Crate_Root & "/../bin/explore", Resolve_Links => True));

   function Launcher_Path return String is (Crate_Root & "/bin/e2e_launcher");

   procedure Prepare (Root : String) is
      Program : constant String := Program_Path;
      Crate   : constant String :=
        Ada.Directories.Containing_Directory
          (Ada.Directories.Containing_Directory (Program));
   begin
      if Root = "" then
         raise Program_Error with "could not create the E2E run directory";
      end if;

      Ada.Environment_Variables.Set (Crate_Root_Environment, Crate);
      Ada.Environment_Variables.Set (Run_Root_Environment, Root);
      Ada.Directories.Create_Path (Root);
      if not GNAT.OS_Lib.Is_Executable_File (Launcher_Path) then
         raise Program_Error with "build e2e_launcher before running the suite";
      end if;
   end Prepare;

   function Program_Path return String is
      Name  : constant String := Ada.Command_Line.Command_Name;
      Found : GNAT.OS_Lib.String_Access :=
        (if Ada.Strings.Fixed.Index (Name, "/") > 0
         then new String'(Name)
         else GNAT.OS_Lib.Locate_Exec_On_Path (Name));
   begin
      if Found = null then
         raise Program_Error with "cannot locate " & Name;
      end if;

      begin
         declare
            Path : constant String :=
              GNAT.OS_Lib.Normalize_Pathname
                (Found.all, Resolve_Links => True);
         begin
            GNAT.OS_Lib.Free (Found);
            return Path;
         end;
      exception
         when others =>
            --  intentional terminal exception barrier
            GNAT.OS_Lib.Free (Found);
            raise;
      end;
   end Program_Path;

   procedure Publish (Root, Temp, Config, Folder : String) is
      package IO renames Ada.Streams.Stream_IO;
      File : IO.File_Type;
   begin
      IO.Create (File, IO.Out_File, Request_Path);
      String'Output (IO.Stream (File), Root);
      String'Output (IO.Stream (File), Temp);
      String'Output (IO.Stream (File), Config);
      String'Output (IO.Stream (File), Folder);
      IO.Close (File);
   end Publish;

   function Request_Path return String is (Run_Root & "/next-session.dat");

   function Required_Environment
     (Name, Description : String) return String
   is
      Value : constant String :=
        Ada.Environment_Variables.Value (Name, "");
   begin
      if Value = "" then
         raise Program_Error with
           "E2E bootstrap " & Description
           & " is unavailable; call E2E_Bootstrap.Prepare first";
      end if;
      return Value;
   end Required_Environment;

   function Run_Root return String is
     (Required_Environment (Run_Root_Environment, "run root"));

end E2E_Bootstrap;
