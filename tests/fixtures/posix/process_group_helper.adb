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
     ("/bin/sh",
      [Ada.Strings.Unbounded.To_Unbounded_String ("-c"),
       Ada.Strings.Unbounded.To_Unbounded_String ("printf ready > ""$1""; sleep 0.7; printf leaked > ""$2"""),
       Ada.Strings.Unbounded.To_Unbounded_String ("sh"),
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
end Process_Group_Helper;
