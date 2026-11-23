with Interfaces.C;
with System.Storage_Elements;

package body Posix_Tools.Commands.Rg.Native_Search is
   function C_Memchr
     (Block : System.Address;
      Value : Interfaces.C.int;
      Size  : Interfaces.C.size_t) return System.Address
     with Import, Convention => C, External_Name => "memchr";

   function C_Memcmp
     (Left  : System.Address;
      Right : System.Address;
      Size  : Interfaces.C.size_t) return Interfaces.C.int
     with Import, Convention => C, External_Name => "memcmp";

   function Find
     (Block         : System.Address;
      Block_Size    : Natural;
      Needle        : System.Address;
      Needle_Size   : Natural;
      Anchor_Value  : Character;
      Anchor_Offset : Natural) return System.Address
   is
      use type Interfaces.C.int;
      use type System.Address;
      use System.Storage_Elements;
      Candidate_Count : constant Natural :=
        (if Needle_Size > Block_Size then 0 else Block_Size - Needle_Size + 1);
      Search       : System.Address;
      Remaining    : Natural;
      Found_Anchor : System.Address;
      Candidate    : System.Address;
      Consumed     : Natural;
   begin
      if Needle_Size = 0 then
         return Block;
      elsif Candidate_Count = 0 or else Anchor_Offset >= Needle_Size then
         return System.Null_Address;
      end if;

      Search := Block + Storage_Offset (Anchor_Offset);
      Remaining := Candidate_Count;
      while Remaining > 0 loop
         Found_Anchor := C_Memchr
           (Search,
            Interfaces.C.int (Character'Pos (Anchor_Value)),
            Interfaces.C.size_t (Remaining));
         if Found_Anchor = System.Null_Address then
            return System.Null_Address;
         end if;

         Candidate := Found_Anchor - Storage_Offset (Anchor_Offset);
         if Needle_Size = 1
           or else C_Memcmp
             (Candidate, Needle, Interfaces.C.size_t (Needle_Size)) = 0
         then
            return Candidate;
         end if;

         Consumed := Natural (Found_Anchor - Search) + 1;
         Search := Found_Anchor + 1;
         Remaining := Remaining - Consumed;
      end loop;
      return System.Null_Address;
   end Find;

   function Find_Last
     (Block      : System.Address;
      Block_Size : Natural;
      Value      : Character) return System.Address
   is
      use System.Storage_Elements;
      type Byte_Array is array (Natural range <>) of Character;
      Bytes : Byte_Array (0 .. Natural'Max (Block_Size, 1) - 1);
      for Bytes'Address use Block;
      pragma Import (Ada, Bytes);
   begin
      if Block_Size = 0 then
         return System.Null_Address;
      end if;
      for Offset in reverse Bytes'Range loop
         if Bytes (Offset) = Value then
            return Block + Storage_Offset (Offset);
         end if;
      end loop;
      return System.Null_Address;
   end Find_Last;

   function Contains_ASCII_Run
     (Block       : System.Address;
      Block_Size  : Natural;
      Low         : Character;
      High        : Character;
      Minimum     : Positive) return Boolean
   is
      type Byte_Array is array (Natural range <>) of Character;
      Bytes : Byte_Array (0 .. Block_Size - 1);
      for Bytes'Address use Block;
      pragma Import (Ada, Bytes);
      Run : Natural := 0;
   begin
      if Block_Size < Minimum then
         return False;
      end if;
      for Value of Bytes loop
         if Value in Low .. High then
            Run := Run + 1;
            if Run >= Minimum then
               return True;
            end if;
         else
            Run := 0;
         end if;
      end loop;
      return False;
   end Contains_ASCII_Run;

end Posix_Tools.Commands.Rg.Native_Search;
