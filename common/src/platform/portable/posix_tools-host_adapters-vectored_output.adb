with Posix_Tools.Host_Adapters.Streams;

package body Posix_Tools.Host_Adapters.Vectored_Output is
   use type System.Address;

   function Write_Standard_Output (Slices : Output_Slice_Array) return Boolean is
   begin
      for Slice of Slices loop
         if Slice.Length > 0 then
            if Slice.Address = System.Null_Address then
               return False;
            end if;
            declare
               Text : String (1 .. Slice.Length);
               for Text'Address use Slice.Address;
               pragma Import (Ada, Text);
            begin
               if not Posix_Tools.Host_Adapters.Streams.Write_Standard_Output (Text) then
                  return False;
               end if;
            end;
         end if;
      end loop;
      return True;
   exception
      when others =>
         --  intentional terminal exception barrier
         return False;
   end Write_Standard_Output;
end Posix_Tools.Host_Adapters.Vectored_Output;
