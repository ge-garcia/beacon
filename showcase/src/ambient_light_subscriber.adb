with Ada.Command_Line;
with Ada.Exceptions;
with Ada.Text_IO;
with Ambient_Light;
with Ambient_Light.Codecs;
with Ambient_Light.Network;
with Beacon;
with Beacon.Bridge;
with Beacon.Transport.UDP;
with GNAT.Sockets;

procedure Ambient_Light_Subscriber is

   --  Keep this instance at Net's accessibility level: the bridge retains Net'Access.
   package Light_Bridge is new Beacon.Bridge
     (Local       => Ambient_Light.AmbientLight,
      Topic_Id    => Ambient_Light.Network.Topic_Id,
      Serialize   => Ambient_Light.Codecs.Serialize_Reading,
      Deserialize => Ambient_Light.Codecs.Deserialize_Reading);

   Net : aliased Beacon.Transport.UDP.UDP_Transport;
   Subscriber : aliased Ambient_Light.AmbientLight.Subscriber (Beacon.Best_Effort);
   Message : Ambient_Light.Reading;

begin
   if Ada.Command_Line.Argument_Count > 2
     or else (for some Index in 1 .. Ada.Command_Line.Argument_Count =>
                Ada.Command_Line.Argument (Index)'Length = 0)
   then
      Ada.Text_IO.Put_Line
        (Ada.Text_IO.Standard_Error, "Usage: ambient_light_subscriber [group] [port]");
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
      return;
   end if;

   declare
      Group : constant String :=
        (if Ada.Command_Line.Argument_Count >= 1 then Ada.Command_Line.Argument (1)
         else Ambient_Light.Network.Default_Group);
      Port : constant GNAT.Sockets.Port_Type :=
        (if Ada.Command_Line.Argument_Count >= 2
         then GNAT.Sockets.Port_Type'Value (Ada.Command_Line.Argument (2))
         else Ambient_Light.Network.Default_Port);
   begin
      Ambient_Light.Network.Open (Net, Group, Port);
      Ambient_Light.AmbientLight.Create_Subscriber (Subscriber);
      Light_Bridge.Start_Ingress (Net'Access);
      Ada.Text_IO.Put_Line
        (Ada.Text_IO.Standard_Error,
         "ambient_light_subscriber: listening on " & Group & ":" & Port'Image);
      Ada.Text_IO.Flush (Ada.Text_IO.Standard_Error);

      loop
         Ambient_Light.AmbientLight.Receive (Subscriber, Message);
         Ada.Text_IO.Put_Line ("AmbientLight:" & Message.Lux'Image & " lux");
         Ada.Text_IO.Flush;
      end loop;
   end;
exception
   when Error : others =>
      --  The worker must stop before its transport closes or goes out of scope.
      Light_Bridge.Stop;
      Beacon.Transport.UDP.Close (Net);
      Ada.Text_IO.Put_Line
        (Ada.Text_IO.Standard_Error,
         "ambient_light_subscriber: " & Ada.Exceptions.Exception_Message (Error));
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
end Ambient_Light_Subscriber;
