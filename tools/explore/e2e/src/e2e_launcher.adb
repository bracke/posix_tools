with Ada.Command_Line;
with Ada.Directories;
with Ada.Environment_Variables;
with Ada.Streams.Stream_IO;
with Ada.Text_IO;
with E2E_Bootstrap;
with E2E_Files;
with Interfaces.C.Strings;
with System;

procedure E2E_Launcher is
   package IO renames Ada.Streams.Stream_IO;
   package Env renames Ada.Environment_Variables;
   package C renames Interfaces.C;
   use type C.int;

   function Exec (Path : C.Strings.chars_ptr; Args : System.Address) return C.int
     with Import, Convention => C, External_Name => "execv";
   function Pid return C.int with Import, Convention => C, External_Name => "getpid";
   function Rename_File (Old_Name, New_Name : C.char_array) return C.int
     with Import, Convention => C, External_Name => "rename";

   procedure Launch (Claim : String);

   procedure Launch (Claim : String) is
      File : IO.File_Type;
   begin
      IO.Open (File, IO.In_File, Claim);
      Ada.Directories.Delete_File (Claim);
      declare
         Input : constant IO.Stream_Access := IO.Stream (File);
         Root  : constant String := String'Input (Input);
         Temp  : constant String := String'Input (Input);
         Config : constant String := String'Input (Input);
         Folder : constant String := String'Input (Input);
         Args : C.Strings.chars_ptr_array (0 .. 4) := [others => C.Strings.Null_Ptr];
      begin
         IO.Close (File);
         Env.Clear ("TMUX");
         Env.Set ("XDG_CONFIG_HOME", Root & "/config");
         Env.Set ("XDG_STATE_HOME", Root & "/state");
         if Temp /= "" then
            Env.Set ("TMPDIR", Temp);
         end if;
         E2E_Files.Write (Root & "/pid", C.int'Image (Pid));
         Args (0) := C.Strings.New_String (E2E_Bootstrap.Explore_Binary);
         if Config /= "" then
            Args (1) := C.Strings.New_String ("--config");
            Args (2) := C.Strings.New_String (Config);
            Args (3) := C.Strings.New_String (Folder);
         else
            Args (1) := C.Strings.New_String (Folder);
         end if;
         if Exec (Args (0), Args'Address) /= 0 then
            Ada.Command_Line.Set_Exit_Status (126);
         end if;
      end;
   end Launch;

begin
   if Ada.Command_Line.Argument_Count = 1 then
      if Ada.Command_Line.Argument (1) = "interrupt" then
         E2E_Files.Write ("waiting", "");
         for Attempt in 1 .. 200 loop
            if Ada.Directories.Exists ("resume") then
               Ada.Text_IO.Put_Line ("survived");
               return;
            end if;
            delay 0.05;
         end loop;
         Ada.Command_Line.Set_Exit_Status (125);
         return;
      elsif Ada.Command_Line.Argument (1) = "touch" then
         E2E_Files.Write ("made", "");
         Ada.Text_IO.Put_Line ("ran");
         return;
      end if;
   end if;
   if Ada.Directories.Exists (E2E_Bootstrap.Run_Root & "/skip-claim") then
      return;
   end if;
   declare
      Path : constant String := E2E_Bootstrap.Request_Path;
      Claim : constant String := Path & C.int'Image (Pid);
   begin
      for Attempt in 1 .. 500 loop
         if Rename_File (C.To_C (Path), C.To_C (Claim)) = 0 then
            Launch (Claim);
            return;
         end if;
         delay 0.01;
      end loop;
      Ada.Command_Line.Set_Exit_Status (125);
   end;
end E2E_Launcher;
