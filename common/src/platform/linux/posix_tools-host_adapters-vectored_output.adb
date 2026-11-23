with Interfaces.C;
with System.Storage_Elements;

package body Posix_Tools.Host_Adapters.Vectored_Output is
   use type Interfaces.C.long;
   use type Interfaces.C.size_t;
   use type System.Address;
   use System.Storage_Elements;

   type Native_Slice is record
      Address : System.Address;
      Length  : Interfaces.C.size_t;
   end record
     with Convention => C;

   type Native_Slice_Array is array (Positive range <>) of aliased Native_Slice
     with Convention => C;

   function C_Writev
     (Descriptor : Interfaces.C.int;
      Slices     : System.Address;
      Count      : Interfaces.C.int) return Interfaces.C.long
     with Import, Convention => C, External_Name => "writev";

   function Write_Standard_Output (Slices : Output_Slice_Array) return Boolean is
      Native       : Native_Slice_Array (1 .. Slices'Length);
      Native_Last  : Natural := 0;
      First        : Positive := 1;
      Retry_Count  : Natural := 0;
   begin
      for Slice of Slices loop
         if Slice.Length > 0 then
            if Slice.Address = System.Null_Address then
               return False;
            end if;
            Native_Last := Native_Last + 1;
            Native (Native_Last) :=
              (Address => Slice.Address,
               Length  => Interfaces.C.size_t (Slice.Length));
         end if;
      end loop;
      if Native_Last = 0 then
         return True;
      end if;

      while First <= Native_Last loop
         declare
            Written : constant Interfaces.C.long :=
              C_Writev
                (1,
                 Native (First)'Address,
                 Interfaces.C.int (Native_Last - First + 1));
         begin
            if Written < 0 then
               Retry_Count := Retry_Count + 1;
               if Retry_Count = 4 then
                  return False;
               end if;
            elsif Written = 0 then
               return False;
            else
               Retry_Count := 0;
               declare
                  Remaining : Interfaces.C.size_t := Interfaces.C.size_t (Written);
               begin
                  while First <= Native_Last and then Remaining >= Native (First).Length loop
                     Remaining := Remaining - Native (First).Length;
                     First := First + 1;
                  end loop;
                  if Remaining > 0 and then First <= Native_Last then
                     Native (First).Address :=
                       Native (First).Address
                       + System.Storage_Elements.Storage_Offset (Remaining);
                     Native (First).Length := Native (First).Length - Remaining;
                  end if;
               end;
            end if;
         end;
      end loop;
      return True;
   exception
      when others =>
         --  intentional terminal exception barrier
         return False;
   end Write_Standard_Output;
end Posix_Tools.Host_Adapters.Vectored_Output;
