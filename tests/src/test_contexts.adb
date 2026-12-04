with Ada.Directories;
with Ada.IO_Exceptions;
with Posix_Tools.Host_Adapters.File_System;
with Posix_Tools.Streams.Bytes;

package body Test_Contexts is
   use type Ada.Streams.Stream_Element_Offset;

   procedure Schedule_Tail_Follow_Event
     (Self       : in out Capturing_Context;
      Path       : String;
      After_Wait : Natural;
      Text       : String;
      Action     : Tail_Follow_Action;
      Replace    : Boolean)
   is
   begin
      if Replace then
         Self.Tail_Follow_Events.Clear;
      end if;
      Self.Tail_Follow_Events.Append
        (Tail_Follow_Event'
           (Path       => Ada.Strings.Unbounded.To_Unbounded_String (Path),
            Text       => Ada.Strings.Unbounded.To_Unbounded_String (Text),
            After_Wait => After_Wait,
            Action     => Action,
            Done       => False));
   end Schedule_Tail_Follow_Event;

   procedure Initialize
     (Self         : in out Capturing_Context;
      Command_Name : String;
      Arguments    : Posix_Tools.Arguments.Vector)
   is
   begin
      Posix_Tools.Commands.Contexts.Initialize
        (Posix_Tools.Commands.Contexts.Context (Self), Command_Name, Arguments);
      Self.Out_Text := Ada.Strings.Unbounded.Null_Unbounded_String;
      Self.Err_Text := Ada.Strings.Unbounded.Null_Unbounded_String;
      Self.Pwd_Text := Ada.Strings.Unbounded.Null_Unbounded_String;
      Self.Locale_Text := Ada.Strings.Unbounded.To_Unbounded_String ("en");
      Self.Env_Vars.Clear;
      Self.Physical_Text := Ada.Strings.Unbounded.To_Unbounded_String ("/physical");
      Self.Input_Text := Ada.Strings.Unbounded.Null_Unbounded_String;
      Self.Input_Position := 1;
      Self.Input_Read_Limit := Natural'Last;
      Self.Input_Failure_Enabled := False;
      Self.Input_Failure_Limit := 0;
      Self.Input_Failures_Remaining := 0;
      Self.Input_Is_Terminal := False;
      Self.Input_Terminal_Name := Ada.Strings.Unbounded.To_Unbounded_String ("/dev/test-tty");
      Self.Output_Is_Terminal := False;
      Self.Error_Is_Terminal := False;
      Self.Node_Name_Text := Ada.Strings.Unbounded.To_Unbounded_String ("test-node");
      Self.Node_Name_Set_Allowed := False;
      Self.Node_Name_Set_Done := False;
      Self.User_Id_Available := True;
      Self.Group_Id_Available := True;
      Self.Redirect_Path := Ada.Strings.Unbounded.Null_Unbounded_String;
      Self.Redirect_Output := False;
      Self.Redirect_Error := False;
      Self.Logical_Pwd_Matches := True;
      Self.Output_Failure_Enabled := False;
      Self.Output_Failure_Limit := 0;
      Self.Output_Exception_Enabled := False;
      Self.Tail_Follow_Limit := 0;
      Self.Tail_Follow_Waits := 0;
      Self.Tail_Follow_Events.Clear;
      Self.Tail_Memory_Bytes := Posix_Tools.Numbers.Count (16 * 1024 * 1024);
      Self.Tail_Spill_Bytes := Posix_Tools.Numbers.Count (1024 * 1024 * 1024);
      Self.Sort_Memory_Bytes := Posix_Tools.Numbers.Count (16 * 1024 * 1024);
      Self.Date_Set_Allowed := False;
      Self.Date_Set_Done := False;
   end Initialize;

   overriding procedure Put (Self : in out Capturing_Context; Text : String) is
      Current_Length : constant Natural := Ada.Strings.Unbounded.Length (Self.Out_Text);
      Remaining      : Natural;
   begin
      if Self.Output_Exception_Enabled then
         raise Constraint_Error with "injected output exception";
      end if;
      if Self.Output_Failure_Enabled then
         if Current_Length >= Self.Output_Failure_Limit then
            Posix_Tools.Commands.Contexts.Mark_Output_Failure
              (Posix_Tools.Commands.Contexts.Context (Self));
            return;
         end if;

         Remaining := Self.Output_Failure_Limit - Current_Length;
         if Text'Length > Remaining then
            if Remaining > 0 then
               Ada.Strings.Unbounded.Append (Self.Out_Text, Text (Text'First .. Text'First + Remaining - 1));
            end if;
            Posix_Tools.Commands.Contexts.Mark_Output_Failure
              (Posix_Tools.Commands.Contexts.Context (Self));
            return;
         end if;
      end if;

      Ada.Strings.Unbounded.Append (Self.Out_Text, Text);
   end Put;

   overriding procedure Put_Bytes
     (Self   : in out Capturing_Context;
      Buffer : Ada.Streams.Stream_Element_Array;
      Last   : Ada.Streams.Stream_Element_Offset)
   is
   begin
      Put (Self, Posix_Tools.Streams.Bytes.To_String (Buffer, Last));
   end Put_Bytes;

   overriding procedure Put_Error (Self : in out Capturing_Context; Text : String) is
      Current_Length : constant Natural := Ada.Strings.Unbounded.Length (Self.Err_Text);
      Remaining      : Natural;
   begin
      if Self.Output_Failure_Enabled then
         if Current_Length >= Self.Output_Failure_Limit then
            Posix_Tools.Commands.Contexts.Mark_Output_Failure
              (Posix_Tools.Commands.Contexts.Context (Self));
            return;
         end if;

         Remaining := Self.Output_Failure_Limit - Current_Length;
         if Text'Length > Remaining then
            if Remaining > 0 then
               Ada.Strings.Unbounded.Append (Self.Err_Text, Text (Text'First .. Text'First + Remaining - 1));
            end if;
            Posix_Tools.Commands.Contexts.Mark_Output_Failure
              (Posix_Tools.Commands.Contexts.Context (Self));
            return;
         end if;
      end if;

      Ada.Strings.Unbounded.Append (Self.Err_Text, Text);
   end Put_Error;

   overriding procedure Put_Line (Self : in out Capturing_Context; Text : String) is
   begin
      Put (Self, Text & Character'Val (10));
   end Put_Line;

   overriding procedure Put_Error_Line (Self : in out Capturing_Context; Text : String) is
      Current_Length : constant Natural := Ada.Strings.Unbounded.Length (Self.Err_Text);
      Line           : constant String := Text & Character'Val (10);
      Remaining      : Natural;
   begin
      if Self.Output_Failure_Enabled then
         if Current_Length >= Self.Output_Failure_Limit then
            Posix_Tools.Commands.Contexts.Mark_Output_Failure
              (Posix_Tools.Commands.Contexts.Context (Self));
            return;
         end if;

         Remaining := Self.Output_Failure_Limit - Current_Length;
         if Line'Length > Remaining then
            if Remaining > 0 then
               Ada.Strings.Unbounded.Append (Self.Err_Text, Line (Line'First .. Line'First + Remaining - 1));
            end if;
            Posix_Tools.Commands.Contexts.Mark_Output_Failure
              (Posix_Tools.Commands.Contexts.Context (Self));
            return;
         end if;
      end if;

      Ada.Strings.Unbounded.Append (Self.Err_Text, Line);
   end Put_Error_Line;

   overriding procedure Read_Standard_Input
     (Self   : in out Capturing_Context;
      Buffer : out Ada.Streams.Stream_Element_Array;
      Last   : out Ada.Streams.Stream_Element_Offset)
   is
      Input  : constant String := Ada.Strings.Unbounded.To_String (Self.Input_Text);
      Target : Ada.Streams.Stream_Element_Offset := Buffer'First;
      Read_Count : Natural := 0;
   begin
      if Self.Input_Position > Input'Length then
         Last := Buffer'First - Ada.Streams.Stream_Element_Offset (1);
         return;
      end if;

      while Target <= Buffer'Last
        and then Self.Input_Position <= Input'Length
        and then Read_Count < Self.Input_Read_Limit
      loop
         Buffer (Target) := Ada.Streams.Stream_Element (Character'Pos (Input (Self.Input_Position)));
         Target := Target + Ada.Streams.Stream_Element_Offset (1);
         Self.Input_Position := Self.Input_Position + 1;
         Read_Count := Read_Count + 1;
      end loop;

      Last := Target - Ada.Streams.Stream_Element_Offset (1);
   end Read_Standard_Input;

   overriding function Try_Read_Standard_Input
     (Self   : in out Capturing_Context;
      Buffer : out Ada.Streams.Stream_Element_Array;
      Last   : out Ada.Streams.Stream_Element_Offset) return Boolean
   is
      Input  : constant String := Ada.Strings.Unbounded.To_String (Self.Input_Text);
      Target : Ada.Streams.Stream_Element_Offset := Buffer'First;
      Read_Count : Natural := 0;
   begin
      if Self.Input_Failure_Enabled and then Self.Input_Position > Self.Input_Failure_Limit then
         Last := Buffer'First - Ada.Streams.Stream_Element_Offset (1);
         if Self.Input_Failures_Remaining > 0 then
            Self.Input_Failures_Remaining := Self.Input_Failures_Remaining - 1;
            if Self.Input_Failures_Remaining = 0 then
               Self.Input_Failure_Enabled := False;
            end if;
         end if;
         return False;
      end if;

      if not Self.Input_Failure_Enabled then
         Read_Standard_Input (Self, Buffer, Last);
         return True;
      end if;

      if Self.Input_Position > Input'Length then
         Last := Buffer'First - Ada.Streams.Stream_Element_Offset (1);
         return True;
      end if;

      while Target <= Buffer'Last
        and then Self.Input_Position <= Input'Length
        and then Self.Input_Position <= Self.Input_Failure_Limit
        and then Read_Count < Self.Input_Read_Limit
      loop
         Buffer (Target) := Ada.Streams.Stream_Element (Character'Pos (Input (Self.Input_Position)));
         Target := Target + Ada.Streams.Stream_Element_Offset (1);
         Self.Input_Position := Self.Input_Position + 1;
         Read_Count := Read_Count + 1;
      end loop;

      Last := Target - Ada.Streams.Stream_Element_Offset (1);
      return True;
   end Try_Read_Standard_Input;

   overriding function Environment_Pairs
     (Self : Capturing_Context) return Posix_Tools.Arguments.Vector is
   begin
      return Self.Env_Vars;
   end Environment_Pairs;

   overriding function Environment_Defined (Self : Capturing_Context; Name : String) return Boolean is
   begin
      for Pair of Self.Env_Vars loop
         if Pair'Length > Name'Length
           and then Pair (Pair'First .. Pair'First + Name'Length - 1) = Name
           and then Pair (Pair'First + Name'Length) = '='
         then
            return True;
         end if;
      end loop;

      return False;
   end Environment_Defined;

   overriding function Environment_Value (Self : Capturing_Context; Name : String) return String is
   begin
      for I in reverse 1 .. Natural (Self.Env_Vars.Length) loop
         declare
            Pair : constant String := Self.Env_Vars.Element (I);
         begin
            if Pair'Length > Name'Length
              and then Pair (Pair'First .. Pair'First + Name'Length - 1) = Name
              and then Pair (Pair'First + Name'Length) = '='
            then
               return Pair (Pair'First + Name'Length + 1 .. Pair'Last);
            end if;
         end;
      end loop;
      return "";
   end Environment_Value;

   overriding function Default_Locale (Self : Capturing_Context) return String is
   begin
      return Ada.Strings.Unbounded.To_String (Self.Locale_Text);
   end Default_Locale;

   overriding function Physical_Current_Directory (Self : Capturing_Context) return String is
   begin
      if Ada.Strings.Unbounded.To_String (Self.Physical_Text) = "__raise_current_directory__" then
         raise Constraint_Error;
      end if;

      return Ada.Strings.Unbounded.To_String (Self.Physical_Text);
   end Physical_Current_Directory;

   overriding function Try_Physical_Current_Directory
     (Self : Capturing_Context;
      Path : out String;
      Last : out Natural) return Boolean
   is
      Physical : constant String := Ada.Strings.Unbounded.To_String (Self.Physical_Text);
   begin
      if Physical = "__raise_current_directory__" or else Physical'Length > Path'Length then
         Last := 0;
         return False;
      end if;

      Last := Physical'Length;
      if Last > 0 then
         Path (Path'First .. Path'First + Last - 1) := Physical;
      end if;

      return True;
   end Try_Physical_Current_Directory;

   overriding function Path_Names_Current_Directory (Self : Capturing_Context; Path : String) return Boolean is
      pragma Unreferenced (Path);
   begin
      return Self.Logical_Pwd_Matches;
   end Path_Names_Current_Directory;

   overriding function Standard_Input_Is_Terminal (Self : Capturing_Context) return Boolean is
   begin
      return Self.Input_Is_Terminal;
   end Standard_Input_Is_Terminal;

   overriding function Standard_Input_Terminal_Name (Self : Capturing_Context) return String is
   begin
      if Self.Input_Is_Terminal then
         return Ada.Strings.Unbounded.To_String (Self.Input_Terminal_Name);
      else
         return "";
      end if;
   end Standard_Input_Terminal_Name;

   overriding function Standard_Output_Is_Terminal (Self : Capturing_Context) return Boolean is
   begin
      return Self.Output_Is_Terminal;
   end Standard_Output_Is_Terminal;

   overriding function Standard_Error_Is_Terminal (Self : Capturing_Context) return Boolean is
   begin
      return Self.Error_Is_Terminal;
   end Standard_Error_Is_Terminal;

   overriding function Current_System_Name (Self : Capturing_Context) return String is
      pragma Unreferenced (Self);
   begin
      return "TestOS";
   end Current_System_Name;

   overriding function Current_Node_Name (Self : Capturing_Context) return String is
   begin
      return Ada.Strings.Unbounded.To_String (Self.Node_Name_Text);
   end Current_Node_Name;

   overriding function Current_Release_Name (Self : Capturing_Context) return String is
      pragma Unreferenced (Self);
   begin
      return "1.2.3";
   end Current_Release_Name;

   overriding function Current_Version_Name (Self : Capturing_Context) return String is
      pragma Unreferenced (Self);
   begin
      return "test-version";
   end Current_Version_Name;

   overriding function Current_Machine_Name (Self : Capturing_Context) return String is
      pragma Unreferenced (Self);
   begin
      return "test-machine";
   end Current_Machine_Name;

   overriding function Current_Login_Name (Self : Capturing_Context) return String is
      pragma Unreferenced (Self);
   begin
      return "session-user";
   end Current_Login_Name;

   overriding function Set_Node_Name (Self : in out Capturing_Context; Name : String) return Boolean is
   begin
      if Self.Node_Name_Set_Allowed and then Name /= "" then
         Self.Node_Name_Text := Ada.Strings.Unbounded.To_Unbounded_String (Name);
         Self.Node_Name_Set_Done := True;
         return True;
      end if;

      return False;
   end Set_Node_Name;

   overriding function Current_User_Id
     (Self : Capturing_Context;
      User_Id : out Posix_Tools.Accounts.Id) return Boolean
   is
   begin
      User_Id := 50000;
      return Self.User_Id_Available;
   end Current_User_Id;

   overriding function Current_Group_Id
     (Self : Capturing_Context;
      Group_Id : out Posix_Tools.Accounts.Id) return Boolean
   is
   begin
      Group_Id := 60000;
      return Self.Group_Id_Available;
   end Current_Group_Id;

   overriding function Current_Supplementary_Group_Ids
     (Self   : Capturing_Context;
      Groups : out Posix_Tools.Host_Adapters.Host.Group_Id_List;
      Last   : out Natural) return Boolean
   is
      pragma Unreferenced (Self);
   begin
      for Index in Groups'Range loop
         Groups (Index) := 0;
      end loop;
      Last := 0;
      if Groups'Length > 0 then
         Groups (Groups'First) := 60000;
         Last := 1;
      end if;
      if Groups'Length > 1 then
         Groups (Groups'First + 1) := 60001;
         Last := 2;
      end if;
      return True;
   end Current_Supplementary_Group_Ids;

   overriding function Current_Group_Ids
     (Self   : Capturing_Context;
      Groups : out Posix_Tools.Host_Adapters.Host.Group_Id_List;
      Last   : out Natural) return Boolean
   is
   begin
      for Index in Groups'Range loop
         Groups (Index) := 0;
      end loop;
      if not Self.Group_Id_Available then
         Last := 0;
         return False;
      end if;
      Last := 0;
      if Groups'Length > 0 then
         Groups (Groups'First) := 60000;
         Last := 1;
      end if;
      if Groups'Length > 1 then
         Groups (Groups'First + 1) := 60001;
         Last := 2;
      end if;
      return True;
   end Current_Group_Ids;

   overriding function User_Group_Ids
     (Self      : Capturing_Context;
      User_Name : String;
      Groups    : out Posix_Tools.Host_Adapters.Host.Group_Id_List;
      Last      : out Natural) return Boolean
   is
      pragma Unreferenced (Self);
   begin
      for Index in Groups'Range loop
         Groups (Index) := 0;
      end loop;

      if User_Name = "named-user" then
         Last := 0;
         if Groups'Length > 0 then
            Groups (Groups'First) := 60002;
            Last := 1;
         end if;
         if Groups'Length > 1 then
            Groups (Groups'First + 1) := 60000;
            Last := 2;
         end if;
         return True;
      end if;

      Last := 0;
      return False;
   end User_Group_Ids;

   overriding function User_Name_For_Id
     (Self : Capturing_Context;
      User_Id : Posix_Tools.Accounts.Id) return String
   is
      pragma Unreferenced (Self);
   begin
      case User_Id is
         when 50000 =>
            return "test-user";
         when 50001 =>
            return "named-user";
         when others =>
            return "";
      end case;
   end User_Name_For_Id;

   overriding function Group_Name_For_Id
     (Self : Capturing_Context;
      Group_Id : Posix_Tools.Accounts.Id) return String
   is
      pragma Unreferenced (Self);
   begin
      case Group_Id is
         when 60000 =>
            return "test-primary";
         when 60001 =>
            return "test-extra";
         when 60002 =>
            return "named-extra";
         when others =>
            return "";
      end case;
   end Group_Name_For_Id;

   overriding function User_Id_For_Name
     (Self : Capturing_Context;
      Name : String;
      User_Id : out Posix_Tools.Accounts.Id) return Boolean
   is
      pragma Unreferenced (Self);
   begin
      if Name = "50000" or else Name = "named-user" then
         User_Id := 50001;
         return True;
      end if;
      declare
         Found : Boolean;
      begin
         User_Id := Posix_Tools.Host_Adapters.File_System.User_Id_For_Name
           (Name, Found);
         return Found;
      end;
   end User_Id_For_Name;

   overriding function Group_Id_For_Name
     (Self : Capturing_Context;
      Name : String;
      Group_Id : out Posix_Tools.Accounts.Id) return Boolean
   is
      pragma Unreferenced (Self);
   begin
      if Name = "60000" then
         Group_Id := 60001;
         return True;
      elsif Name = "named-extra" then
         Group_Id := 60002;
         return True;
      end if;
      declare
         Found : Boolean;
      begin
         Group_Id := Posix_Tools.Host_Adapters.File_System.Group_Id_For_Name
           (Name, Found);
         return Found;
      end;
   end Group_Id_For_Name;

   overriding function Tail_Follow_Poll_Limit (Self : Capturing_Context) return Natural is
   begin
      return Self.Tail_Follow_Limit;
   end Tail_Follow_Poll_Limit;

   overriding procedure Tail_Follow_Wait (Self : in out Capturing_Context) is
   begin
      Self.Tail_Follow_Waits := Self.Tail_Follow_Waits + 1;
      for I in 1 .. Natural (Self.Tail_Follow_Events.Length) loop
         declare
            Event : Tail_Follow_Event :=
              Self.Tail_Follow_Events.Element (I);
            Path : constant String :=
              Ada.Strings.Unbounded.To_String (Event.Path);
            Text : constant String :=
              Ada.Strings.Unbounded.To_String (Event.Text);
            Moved_Path : constant String := Path & ".tail-follow-old";
            Written : Boolean := True;
         begin
            if not Event.Done
              and then Self.Tail_Follow_Waits >= Event.After_Wait
              and then Path /= ""
            then
               case Event.Action is
                  when Delete_Tail_File =>
                     Ada.Directories.Delete_File (Path);

                  when Replace_Tail_File =>
                     if Ada.Directories.Exists (Moved_Path) then
                        Ada.Directories.Delete_File (Moved_Path);
                     end if;
                     Ada.Directories.Rename (Path, Moved_Path);
                     Posix_Tools.Host_Adapters.File_System.Write_File
                       (Path, Text, Append_Mode => False, Ok => Written);

                  when Rewrite_Tail_File =>
                     Posix_Tools.Host_Adapters.File_System.Write_File
                       (Path, Text, Append_Mode => False, Ok => Written);

                  when Rename_And_Append_Tail_File =>
                     if Ada.Directories.Exists (Moved_Path) then
                        Ada.Directories.Delete_File (Moved_Path);
                     end if;
                     Ada.Directories.Rename (Path, Moved_Path);
                     Posix_Tools.Host_Adapters.File_System.Write_File
                       (Moved_Path, Text, Append_Mode => True, Ok => Written);

                  when Append_To_Tail_File =>
                     Posix_Tools.Host_Adapters.File_System.Write_File
                       (Path, Text, Append_Mode => True, Ok => Written);
               end case;
               if not Written then
                  raise Ada.IO_Exceptions.Use_Error with
                    "could not update tail follow fixture";
               end if;
               Event.Done := True;
               Self.Tail_Follow_Events.Replace_Element (I, Event);
            end if;
         end;
      end loop;
   end Tail_Follow_Wait;

   overriding function Tail_Max_Spill_Bytes (Self : Capturing_Context) return Posix_Tools.Numbers.Count is
   begin
      return Self.Tail_Spill_Bytes;
   end Tail_Max_Spill_Bytes;

   overriding function Tail_Memory_Threshold (Self : Capturing_Context) return Posix_Tools.Numbers.Count is
   begin
      return Self.Tail_Memory_Bytes;
   end Tail_Memory_Threshold;

   overriding function Sort_Memory_Threshold (Self : Capturing_Context) return Posix_Tools.Numbers.Count is
   begin
      return Self.Sort_Memory_Bytes;
   end Sort_Memory_Threshold;

   overriding function Set_System_Date_Time
     (Self : in out Capturing_Context;
      Time : Ada.Calendar.Time) return Boolean
   is
      pragma Unreferenced (Time);
   begin
      Self.Date_Set_Done := Self.Date_Set_Allowed;
      return Self.Date_Set_Allowed;
   end Set_System_Date_Time;

   overriding function Execute_Utility
     (Self      : in out Capturing_Context;
      Utility   : String;
      Arguments : Posix_Tools.Arguments.Vector) return Posix_Tools.Process_Results.Outcome
   is
      Status : Integer;
      Invoked : Boolean;
   begin
      if Utility = "xargs-signal-9" then
         return (Kind => Posix_Tools.Process_Results.Signalled, Signal_Number => 9);
      elsif Utility = "xargs-cannot-invoke" then
         return (Kind => Posix_Tools.Process_Results.Not_Executable);
      elsif Utility'Length > 13 and then Utility (Utility'First .. Utility'First + 12) = "xargs-status-" then
         return (Kind => Posix_Tools.Process_Results.Exited,
                 Exit_Code => Integer'Value (Utility (Utility'First + 13 .. Utility'Last)));
      end if;
      Invoked := Execute_Utility (Self, Utility, Arguments, Status);
      if Invoked then
         return (Kind => Posix_Tools.Process_Results.Exited, Exit_Code => Status);
      elsif Status = 127 then
         return (Kind => Posix_Tools.Process_Results.Not_Found);
      elsif Status = 126 then
         return (Kind => Posix_Tools.Process_Results.Not_Executable);
      else
         return (Kind => Posix_Tools.Process_Results.Host_Error);
      end if;
   end Execute_Utility;

   overriding function Execute_Utility
     (Self        : in out Capturing_Context;
      Utility     : String;
      Arguments   : Posix_Tools.Arguments.Vector;
      Exit_Status : out Integer) return Boolean
   is
   begin
      if Utility = "echo" then
         for I in 1 .. Natural (Arguments.Length) loop
            if I > 1 then
               Put (Self, " ");
            end if;
            Put (Self, Arguments.Element (I));
         end loop;
         Put_Line (Self, "");
         Exit_Status := 0;
         return True;
      elsif Utility = "true" then
         Exit_Status := 0;
         return True;
      elsif Utility = "false" then
         Exit_Status := 1;
         return True;
      elsif Utility = "xargs-cannot-invoke" then
         Exit_Status := 126;
         return True;
      elsif Utility = "xargs-status-127" then
         Exit_Status := 127;
         return True;
      elsif Utility = "xargs-status-255" then
         Exit_Status := 255;
         return True;
      elsif Utility = "xargs-signal-9" then
         --  128 plus the signal number, as the host adapter reports it.
         Exit_Status := 137;
         return True;
      else
         Exit_Status := 127;
         return False;
      end if;
   end Execute_Utility;

   overriding function Execute_Utility_With_Environment
     (Self        : in out Capturing_Context;
      Utility     : String;
      Arguments   : Posix_Tools.Arguments.Vector;
      Environment : Posix_Tools.Arguments.Vector;
      Exit_Status : out Integer) return Boolean
   is
      function Environment_Value (Name : String) return String is
      begin
         for I in reverse 1 .. Natural (Environment.Length) loop
            declare
               Pair : constant String := Environment.Element (I);
            begin
               if Pair'Length > Name'Length
                 and then Pair (Pair'First .. Pair'First + Name'Length - 1) = Name
                 and then Pair (Pair'First + Name'Length) = '='
               then
                  return Pair (Pair'First + Name'Length + 1 .. Pair'Last);
               end if;
            end;
         end loop;
         return "";
      end Environment_Value;
   begin
      if Utility = "printenv" then
         for I in 1 .. Natural (Arguments.Length) loop
            Put_Line (Self, Environment_Value (Arguments.Element (I)));
         end loop;
         Exit_Status := 0;
         return True;
      else
         return Execute_Utility (Self, Utility, Arguments, Exit_Status);
      end if;
   end Execute_Utility_With_Environment;

   overriding function Execute_Utility_With_Nice_Adjustment
     (Self        : in out Capturing_Context;
      Utility     : String;
      Arguments   : Posix_Tools.Arguments.Vector;
      Adjustment  : Integer;
      Exit_Status : out Integer) return Boolean
   is
   begin
      Self.Last_Nice_Adjustment := Adjustment;
      return Execute_Utility (Self, Utility, Arguments, Exit_Status);
   end Execute_Utility_With_Nice_Adjustment;

   overriding function Execute_Utility_With_Timeout
     (Self        : in out Capturing_Context;
      Utility     : String;
      Arguments   : Posix_Tools.Arguments.Vector;
      Timeout_Ms  : Natural;
      Exit_Status : out Integer;
      Timed_Out   : out Boolean) return Boolean
   is
      pragma Unreferenced (Arguments);
   begin
      Timed_Out := False;
      if Utility = "timeout-ok" then
         Put (Self, "done" & Character'Val (10));
         Exit_Status := 0;
         return True;
      elsif Utility = "timeout-status-7" then
         Exit_Status := 7;
         return True;
      elsif Utility = "timeout-slow" then
         Timed_Out := Timeout_Ms > 0;
         Exit_Status := 124;
         return True;
      elsif Utility = "timeout-cannot-invoke" then
         Exit_Status := 126;
         return False;
      elsif Utility = "timeout-host-error" then
         Exit_Status := 125;
         return False;
      else
         Exit_Status := 127;
         return False;
      end if;
   end Execute_Utility_With_Timeout;

   overriding function Execute_Utility_With_Redirected_Output
     (Self            : in out Capturing_Context;
      Utility         : String;
      Arguments       : Posix_Tools.Arguments.Vector;
      Output_Path     : String;
      Redirect_Output : Boolean;
      Redirect_Error  : Boolean;
      Exit_Status     : out Integer) return Boolean
   is
   begin
      Self.Redirect_Path := Ada.Strings.Unbounded.To_Unbounded_String (Output_Path);
      Self.Redirect_Output := Redirect_Output;
      Self.Redirect_Error := Redirect_Error;
      return Execute_Utility (Self, Utility, Arguments, Exit_Status);
   end Execute_Utility_With_Redirected_Output;

   procedure Set_Environment_Value (Self : in out Capturing_Context; Name, Value : String) is
      Pair : constant String := Name & "=" & Value;
   begin
      for I in 1 .. Natural (Self.Env_Vars.Length) loop
         declare
            Existing : constant String := Self.Env_Vars.Element (I);
         begin
            if Existing'Length > Name'Length
              and then Existing (Existing'First .. Existing'First + Name'Length - 1) = Name
              and then Existing (Existing'First + Name'Length) = '='
            then
               Self.Env_Vars.Replace_Element (I, Pair);
               if Name = "PWD" then
                  Self.Pwd_Text := Ada.Strings.Unbounded.To_Unbounded_String (Value);
               elsif Name = "LC_ALL" then
                  Self.Locale_Text := Ada.Strings.Unbounded.To_Unbounded_String (Value);
               end if;
               return;
            end if;
         end;
      end loop;
      Self.Env_Vars.Append (Pair);
      if Name = "PWD" then
         Self.Pwd_Text := Ada.Strings.Unbounded.To_Unbounded_String (Value);
      elsif Name = "LC_ALL" then
         Self.Locale_Text := Ada.Strings.Unbounded.To_Unbounded_String (Value);
      end if;
   end Set_Environment_Value;

   procedure Set_Locale (Self : in out Capturing_Context; Value : String) is
   begin
      Self.Locale_Text := Ada.Strings.Unbounded.To_Unbounded_String (Value);
   end Set_Locale;

   procedure Set_Logical_Pwd_Matches_Current_Directory (Self : in out Capturing_Context; Value : Boolean) is
   begin
      Self.Logical_Pwd_Matches := Value;
   end Set_Logical_Pwd_Matches_Current_Directory;

   procedure Set_Physical_Current_Directory (Self : in out Capturing_Context; Value : String) is
   begin
      Self.Physical_Text := Ada.Strings.Unbounded.To_Unbounded_String (Value);
   end Set_Physical_Current_Directory;

   procedure Set_Standard_Input (Self : in out Capturing_Context; Value : String) is
   begin
      Self.Input_Text := Ada.Strings.Unbounded.To_Unbounded_String (Value);
      Self.Input_Position := 1;
   end Set_Standard_Input;

   procedure Set_Standard_Input_Read_Limit
     (Self : in out Capturing_Context;
      Byte_Count : Natural) is
   begin
      Self.Input_Read_Limit := Byte_Count;
   end Set_Standard_Input_Read_Limit;

   procedure Set_Standard_Input_Failure_After (Self : in out Capturing_Context; Byte_Count : Natural) is
   begin
      Self.Input_Failure_Enabled := True;
      Self.Input_Failure_Limit := Byte_Count;
      Self.Input_Failures_Remaining := 0;
   end Set_Standard_Input_Failure_After;

   procedure Set_Standard_Input_Failure_Once_After
     (Self : in out Capturing_Context;
      Byte_Count : Natural) is
   begin
      Self.Input_Failure_Enabled := True;
      Self.Input_Failure_Limit := Byte_Count;
      Self.Input_Failures_Remaining := 1;
   end Set_Standard_Input_Failure_Once_After;

   procedure Set_Standard_Input_Is_Terminal (Self : in out Capturing_Context; Value : Boolean) is
   begin
      Self.Input_Is_Terminal := Value;
   end Set_Standard_Input_Is_Terminal;

   procedure Set_Standard_Output_Is_Terminal (Self : in out Capturing_Context; Value : Boolean) is
   begin
      Self.Output_Is_Terminal := Value;
   end Set_Standard_Output_Is_Terminal;

   procedure Set_Standard_Error_Is_Terminal (Self : in out Capturing_Context; Value : Boolean) is
   begin
      Self.Error_Is_Terminal := Value;
   end Set_Standard_Error_Is_Terminal;

   procedure Set_Node_Name_Allowed (Self : in out Capturing_Context; Value : Boolean) is
   begin
      Self.Node_Name_Set_Allowed := Value;
   end Set_Node_Name_Allowed;

   procedure Set_Current_User_Available (Self : in out Capturing_Context; Value : Boolean) is
   begin
      Self.User_Id_Available := Value;
   end Set_Current_User_Available;

   procedure Set_Current_Group_Available (Self : in out Capturing_Context; Value : Boolean) is
   begin
      Self.Group_Id_Available := Value;
   end Set_Current_Group_Available;

   function Node_Name_Set_Called (Self : Capturing_Context) return Boolean is
   begin
      return Self.Node_Name_Set_Done;
   end Node_Name_Set_Called;

   function Captured_Node_Name (Self : Capturing_Context) return String is
   begin
      return Ada.Strings.Unbounded.To_String (Self.Node_Name_Text);
   end Captured_Node_Name;

   function Redirected_Output_Path (Self : Capturing_Context) return String is
   begin
      return Ada.Strings.Unbounded.To_String (Self.Redirect_Path);
   end Redirected_Output_Path;

   function Redirected_Output_Enabled (Self : Capturing_Context) return Boolean is
   begin
      return Self.Redirect_Output;
   end Redirected_Output_Enabled;

   function Redirected_Error_Enabled (Self : Capturing_Context) return Boolean is
   begin
      return Self.Redirect_Error;
   end Redirected_Error_Enabled;

   function Nice_Adjustment (Self : Capturing_Context) return Integer is
   begin
      return Self.Last_Nice_Adjustment;
   end Nice_Adjustment;

   procedure Set_Output_Failure_After (Self : in out Capturing_Context; Byte_Count : Natural) is
   begin
      Self.Output_Failure_Enabled := True;
      Self.Output_Failure_Limit := Byte_Count;
   end Set_Output_Failure_After;

   procedure Set_Output_Exception (Self : in out Capturing_Context) is
   begin
      Self.Output_Exception_Enabled := True;
   end Set_Output_Exception;

   procedure Set_Tail_Follow_Append
     (Self       : in out Capturing_Context;
      Path       : String;
      After_Wait : Natural;
      Text       : String)
   is
   begin
      Schedule_Tail_Follow_Event
        (Self, Path, After_Wait, Text, Append_To_Tail_File, Replace => True);
   end Set_Tail_Follow_Append;

   procedure Add_Tail_Follow_Append
     (Self       : in out Capturing_Context;
      Path       : String;
      After_Wait : Natural;
      Text       : String)
   is
   begin
      Schedule_Tail_Follow_Event
        (Self, Path, After_Wait, Text, Append_To_Tail_File, Replace => False);
   end Add_Tail_Follow_Append;

   procedure Set_Tail_Follow_Replace
     (Self       : in out Capturing_Context;
      Path       : String;
      After_Wait : Natural;
      Text       : String)
   is
   begin
      Schedule_Tail_Follow_Event
        (Self, Path, After_Wait, Text, Replace_Tail_File, Replace => True);
   end Set_Tail_Follow_Replace;

   procedure Set_Tail_Follow_Rewrite
     (Self       : in out Capturing_Context;
      Path       : String;
      After_Wait : Natural;
      Text       : String) is
   begin
      Schedule_Tail_Follow_Event
        (Self, Path, After_Wait, Text, Rewrite_Tail_File, Replace => True);
   end Set_Tail_Follow_Rewrite;

   procedure Set_Tail_Follow_Rename_And_Append
     (Self       : in out Capturing_Context;
      Path       : String;
      After_Wait : Natural;
      Text       : String)
   is
   begin
      Schedule_Tail_Follow_Event
        (Self,
         Path,
         After_Wait,
         Text,
         Rename_And_Append_Tail_File,
         Replace => True);
   end Set_Tail_Follow_Rename_And_Append;

   procedure Set_Tail_Follow_Delete
     (Self       : in out Capturing_Context;
      Path       : String;
      After_Wait : Natural) is
   begin
      Schedule_Tail_Follow_Event
        (Self, Path, After_Wait, "", Delete_Tail_File, Replace => True);
   end Set_Tail_Follow_Delete;

   procedure Set_Tail_Follow_Poll_Limit (Self : in out Capturing_Context; Value : Natural) is
   begin
      Self.Tail_Follow_Limit := Value;
   end Set_Tail_Follow_Poll_Limit;

   procedure Set_Tail_Resource_Limits
     (Self             : in out Capturing_Context;
      Memory_Threshold : Posix_Tools.Numbers.Count;
      Max_Spill_Bytes  : Posix_Tools.Numbers.Count)
   is
   begin
      Self.Tail_Memory_Bytes := Memory_Threshold;
      Self.Tail_Spill_Bytes := Max_Spill_Bytes;
   end Set_Tail_Resource_Limits;

   procedure Set_Sort_Memory_Threshold
     (Self  : in out Capturing_Context;
      Value : Posix_Tools.Numbers.Count) is
   begin
      Self.Sort_Memory_Bytes := Value;
   end Set_Sort_Memory_Threshold;

   procedure Set_Date_Set_Allowed (Self : in out Capturing_Context; Value : Boolean) is
   begin
      Self.Date_Set_Allowed := Value;
   end Set_Date_Set_Allowed;

   function Date_Set_Called (Self : Capturing_Context) return Boolean is
   begin
      return Self.Date_Set_Done;
   end Date_Set_Called;

   function Output (Self : Capturing_Context) return String is
   begin
      return Ada.Strings.Unbounded.To_String (Self.Out_Text);
   end Output;

   function Error_Output (Self : Capturing_Context) return String is
   begin
      return Ada.Strings.Unbounded.To_String (Self.Err_Text);
   end Error_Output;
end Test_Contexts;
