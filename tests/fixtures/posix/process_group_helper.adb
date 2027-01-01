with Terminate_Test;
with Ada.Interrupts.Names;
with GNAT.OS_Lib;
with System;
with Ada.Command_Line;
with Ada.Real_Time;
with Ada.Strings.Unbounded;
with Ada.Text_IO;
with Hostkit.Spawn;
with Interfaces.C;
with Project_Tools.Files;

--  Leave a descendant in the original group, then join the driver's group.
--  Finite even with broken cleanup, so the regression cannot hang the suite.
procedure Process_Group_Helper is
   procedure Move_Group is
      use type Ada.Real_Time.Time;
      use type Hostkit.Spawn.Spawn_Outcome;
      use type Interfaces.C.int;
      function Getppid return Interfaces.C.int
        with Import, Convention => C, External_Name => "getppid";
      function Getpgid (Pid : Interfaces.C.int) return Interfaces.C.int
        with Import, Convention => C, External_Name => "getpgid";
      function Setpgid (Pid, Group : Interfaces.C.int) return Interfaces.C.int
        with Import, Convention => C, External_Name => "setpgid";
      Child : Hostkit.Spawn.Process_Handle;
      State : Hostkit.Spawn.Status;
      Ready : constant String := Ada.Command_Line.Argument (1);
      Marker : constant String := Ada.Command_Line.Argument (2);
      Deadline : constant Ada.Real_Time.Time := Ada.Real_Time.Clock + Ada.Real_Time.Seconds (1);
   begin
      if Hostkit.Spawn.Start
        (Ada.Command_Line.Command_Name,
         [Ada.Strings.Unbounded.To_Unbounded_String ("marker"),
          Ada.Strings.Unbounded.To_Unbounded_String (Ready),
          Ada.Strings.Unbounded.To_Unbounded_String (Marker)],
         (others => <>), Child) /= Hostkit.Spawn.Spawn_Ok
      then
         Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
         return;
      end if;
      while not Project_Tools.Files.File_Exists (Ready) loop
         exit when Ada.Real_Time.Clock >= Deadline;
         delay 0.005;
      end loop;
      if not Project_Tools.Files.File_Exists (Ready) or else Setpgid (0, Getpgid (Getppid)) /= 0 then
         Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
         return;
      end if;
      Ada.Text_IO.Put_Line ("moved");
      Ada.Text_IO.Flush;
      delay 2.0;
      if Hostkit.Spawn.Wait (Child, Hostkit.Spawn.Wait_Block, State) then
         Hostkit.Spawn.Release (Child);
      end if;
   end Move_Group;

   use Ada.Command_Line;
   use type Interfaces.C.int;
   package Signals renames Ada.Interrupts.Names;
   subtype Int is Interfaces.C.int;
   function Fork return Int with Import, Convention => C, External_Name => "fork";
   function Getpid return Int with Import, Convention => C, External_Name => "getpid";
   function Kill (Pid, Signal : Int) return Int with Import, Convention => C, External_Name => "kill";
   procedure Quit (Code : Int) with Import, Convention => C, External_Name => "_exit", No_Return;
   function Signal (Sig : Int; Handler : System.Address) return System.Address
     with Import, Convention => C, External_Name => "signal";
   Self : constant Int := Getpid;
   procedure Send (Sig : Ada.Interrupts.Interrupt_ID) is
   begin
      if Kill (Self, Int (Sig)) /= 0 then
         Quit (1);
      end if;
   end Send;
   procedure Start_Child (Resume : Boolean; Marker : String := "") is
      Child : constant Int := Fork;
   begin
      if Child < 0 then
         Quit (1);
      elsif Child = 0 then
         if Resume then
            delay 0.1;
            Send (Signals.SIGCONT);
         else
            delay 1.0;
            Project_Tools.Files.Write_Text_File (Marker, "leaked");
         end if;
         Quit (0);
      end if;
   end Start_Child;
   Mode : constant String := (if Argument_Count = 0 then "" else Argument (1));
begin
   if Argument_Count = 0 then
      Quit (17);
   elsif Mode = "exit" then
      Quit (Int'Value (Argument (2)));
   elsif Mode = "signal" then
      Send (Signals.SIGTERM);
   elsif Mode = "resume" then
      for I in 1 .. 2 loop
         Start_Child (True);
         Send (Signals.SIGSTOP);
      end loop;
      Quit (37);
   elsif Mode in "ignore" | "handle" then
      declare
         Old : constant System.Address := Signal
           (Int (Signals.SIGTERM), (if Mode = "ignore" then System'To_Address (1) else Terminate_Test'Address));
         pragma Unreferenced (Old);
      begin
         delay 5.0;
         Quit (1);
      end;
   elsif Mode = "stop" then
      Project_Tools.Files.Write_Raw_File (Argument (2), Self'Image);
      Start_Child (False, Argument (3));
      Send (Signals.SIGSTOP);
      --  A host may stop the process a little after the call returned; running on, it would have ended by then.
      delay 5.0;
   elsif Mode = "leave" then
      Start_Child (False, Argument (2));
      Quit (7);
   elsif Mode = "capture" then
      declare
         Buffer : String (1 .. 256);
         Last : Integer;
         Suffix : constant String := ASCII.NUL & ASCII.LF;
      begin
         loop
            Last := GNAT.OS_Lib.Read (GNAT.OS_Lib.Standin, Buffer'Address, Buffer'Length);
            exit when Last = 0;
            if Last < 0 or else GNAT.OS_Lib.Write (GNAT.OS_Lib.Standout, Buffer'Address, Last) /= Last then
               Quit (1);
            end if;
         end loop;
         if GNAT.OS_Lib.Write (GNAT.OS_Lib.Standout, Suffix'Address, 2) /= 2 then
            Quit (1);
         end if;
      end;
   elsif Mode = "marker" then
      Project_Tools.Files.Write_Text_File (Argument (2), "ready");
      delay 0.7;
      Project_Tools.Files.Write_Text_File (Argument (3), "leaked");
   else
      Move_Group;
   end if;
end Process_Group_Helper;
