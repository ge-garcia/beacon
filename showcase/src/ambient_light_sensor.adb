with Ada.Command_Line;
with Ada.Exceptions;
with Ada.Real_Time; use Ada.Real_Time;
with Ada.Text_IO;
with Ambient_Light;
with Ambient_Light.Codecs;
with Ambient_Light.Network;
with Beacon;
with Beacon.Bridge;
with Beacon.Transport.UDP;
with GNAT.Sockets;

procedure Ambient_Light_Sensor is

   --  Keep this instance at Net's accessibility level: the bridge retains Net'Access.
   package Light_Bridge is new Beacon.Bridge
     (Local       => Ambient_Light.AmbientLight,
      Topic_Id    => Ambient_Light.Network.Topic_Id,
      Serialize   => Ambient_Light.Codecs.Serialize_Reading,
      Deserialize => Ambient_Light.Codecs.Deserialize_Reading);

   Net : aliased Beacon.Transport.UDP.UDP_Transport;
   Device : Ambient_Light.Sensor;

begin
   if Ada.Command_Line.Argument_Count > 3
     or else (for some Index in 1 .. Ada.Command_Line.Argument_Count =>
                Ada.Command_Line.Argument (Index)'Length = 0)
   then
      Ada.Text_IO.Put_Line
        (Ada.Text_IO.Standard_Error,
         "Usage: ambient_light_sensor [device-directory] [group] [port]");
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
      return;
   end if;

   declare
      Device_Path : constant String :=
        (if Ada.Command_Line.Argument_Count >= 1 then Ada.Command_Line.Argument (1)
         else Ambient_Light.Default_Device_Path);
      Group : constant String :=
        (if Ada.Command_Line.Argument_Count >= 2 then Ada.Command_Line.Argument (2)
         else Ambient_Light.Network.Default_Group);
      Port : constant GNAT.Sockets.Port_Type :=
        (if Ada.Command_Line.Argument_Count >= 3
         then GNAT.Sockets.Port_Type'Value (Ada.Command_Line.Argument (3))
         else Ambient_Light.Network.Default_Port);
      Next : Time;
   begin
      Ambient_Light.Network.Open (Net, Group, Port);
      Light_Bridge.Start_Egress (Net'Access, Beacon.Best_Effort);
      Ambient_Light.Initialize (Device);
      Next := Clock;

      loop
         Ambient_Light.Poll (Device, Device_Path);

         Next := Next + Milliseconds (500);
         delay until Next;
      end loop;
   end;
exception
   when Error : others =>
      --  The worker must stop before its transport closes or goes out of scope.
      Light_Bridge.Stop;
      Beacon.Transport.UDP.Close (Net);
      Ada.Text_IO.Put_Line
        (Ada.Text_IO.Standard_Error,
         "ambient_light_sensor: " & Ada.Exceptions.Exception_Message (Error));
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
end Ambient_Light_Sensor;
