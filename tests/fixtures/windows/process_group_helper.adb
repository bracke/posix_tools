with Ada.Command_Line;

--  The process-group regression is POSIX-only and skips this companion.
procedure Process_Group_Helper is
begin
   Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
end Process_Group_Helper;
