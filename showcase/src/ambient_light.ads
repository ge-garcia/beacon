private with Ada.Numerics.Big_Numbers.Big_Reals;
with Beacon.Topic;

package Ambient_Light is

   Default_Device_Path : constant String := "/sys/bus/iio/devices/iio:device0";

   type Reading is record
      Lux : Long_Float;
   end record;

   package AmbientLight is new Beacon.Topic
     (Message_Type => Reading, Queue_Depth => 8);

   type Sensor is limited private;

   --  Creates the topic's one publisher. Call once, before Poll.
   procedure Initialize (Device : in out Sensor);

   --  Reads raw, scale and offset from Device_Path. All three files are required.
   --  Publishes the first reading, then changes greater than 3% of the last publication.
   --  Register subscribers before the first call. Invalid input raises an exception
   --  without publication or a baseline change.
   procedure Poll
     (Device : in out Sensor;
      Device_Path : String := Default_Device_Path);

private

   package Big_Reals renames Ada.Numerics.Big_Numbers.Big_Reals;

   type Sensor is limited record
      Publisher          : AmbientLight.Publisher;
      Initial_Reading    : Boolean := True;
      Last_Published_Lux : Big_Reals.Valid_Big_Real := 0.0;
   end record;

end Ambient_Light;
