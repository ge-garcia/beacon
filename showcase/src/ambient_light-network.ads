with Beacon.Transport.UDP;
with Beacon.Wire;
with GNAT.Sockets;

package Ambient_Light.Network is

   Default_Group : constant String := "239.255.0.1";
   Default_Port  : constant GNAT.Sockets.Port_Type := 5000;
   Topic_Id      : constant Beacon.Wire.Topic_Id_Type := 3;

   --  Opens T on an IPv4 multicast group and a nonzero UDP port.
   --  Invalid endpoints raise an exception before T opens a socket.
   procedure Open
     (T     : in out Beacon.Transport.UDP.UDP_Transport;
      Group : String;
      Port  : GNAT.Sockets.Port_Type);

end Ambient_Light.Network;
