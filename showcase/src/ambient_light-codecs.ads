with Beacon.Wire;

package Ambient_Light.Codecs is

   Reading_Bytes : constant := 8;

   --  Writes finite, nonnegative lux as an IEEE 754 binary64 value in network byte order.
   --  Clears the rest of Buffer and sets Last to the last payload index.
   --  Invalid or unrepresentable lux raises Constraint_Error.
   procedure Serialize_Reading
     (Msg    : Reading;
      Buffer : out Beacon.Wire.Byte_Array;
      Last   : out Natural)
     with Pre => Buffer'Length >= Reading_Bytes;

   --  Accepts exactly eight bytes containing finite, nonnegative lux.
   --  Sets Valid to False and Msg.Lux to zero for invalid input.
   procedure Deserialize_Reading
     (Buffer : Beacon.Wire.Byte_Array;
      Msg    : out Reading;
      Valid  : out Boolean);

end Ambient_Light.Codecs;
