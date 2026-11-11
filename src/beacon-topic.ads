--  Beacon.Topic: one instantiation for each message type.
--
--     package Telemetry_Topic is new Beacon.Topic
--       (Message_Type => Telemetry_Reading, Queue_Depth => 32);
--
--  A publisher sends only Message_Type values, and a subscriber receives
--  only Message_Type values. No other path exists (design rule 1).
--
--  Static model (design rule 4): each instantiation has a fixed table of
--  Max_Subscribers queues. The table uses memory for all of them, also
--  when fewer subscribers register. Rules for the user:
--    * Register each subscriber at startup, before the first Publish.
--    * Register from one task only. Registration is not task-safe.
--  After registration, Publish, Receive and the queries are task-safe.
--
--  Single writer: each instantiation has one Publisher. Create_Publisher
--  refuses a second one.
--
--  Runtime: this package needs protected types with entries. Use a
--  Jorvik light-tasking runtime or a full runtime. Ravenscar cannot host
--  this package: it allows one entry in each protected object, and
--  Bounded_Queue has two. A ZFP runtime cannot host this package; use
--  Beacon.Queue directly on ZFP.

with Beacon.Queue;

generic
   type Message_Type is private;
   Queue_Depth     : Positive;
   Max_Subscribers : Positive := 8;
package Beacon.Topic is

   type Publisher is limited private;
   type Subscriber (Mode : Delivery_Mode) is limited private;

   ---------------
   -- Publisher --
   ---------------

   --  True after Create_Publisher has run for this instantiation.
   function Has_Publisher return Boolean;

   --  True after Create_Publisher has run on P.
   function Is_Created (P : Publisher) return Boolean;

   --  Makes P the one publisher of this instantiation.
   procedure Create_Publisher (P : in out Publisher)
     with Pre  => not Has_Publisher and then not Is_Created (P),
          Post => Has_Publisher and then Is_Created (P);

   --  Sends Msg to each registered subscriber, in registration order.
   --  Reliable subscriber with a full queue: Publish blocks until the
   --  queue has room. While Publish blocks, the subscribers registered
   --  after this one do not get Msg.
   --  Best_Effort subscriber with a full queue: the oldest message is
   --  dropped and counted. Publish does not block.
   --  With zero registered subscribers, Publish does nothing.
   procedure Publish (P : Publisher; Msg : Message_Type)
     with Pre => Is_Created (P);

   --  Sends Msg to each registered subscriber that has room, and does not
   --  block. Delivered is False if one or more Reliable subscribers were
   --  full. Those subscribers do not get Msg. All other subscribers get
   --  Msg (partial delivery).
   --  Open decision (README, Week 4): keep partial delivery, or change to
   --  all-or-nothing. Partial delivery is simpler and is the same as the
   --  per-reader queues of DDS.
   procedure Try_Publish
     (P         : Publisher;
      Msg       : Message_Type;
      Delivered : out Boolean)
     with Pre => Is_Created (P);

   ----------------
   -- Subscriber --
   ----------------

   --  Number of registered subscribers.
   function Subscriber_Count return Natural
     with Post => Subscriber_Count'Result <= Max_Subscribers;

   --  True after Create_Subscriber has run on S.
   function Is_Registered (S : Subscriber) return Boolean;

   --  Gives S the next queue in the table. The table keeps the queue, and
   --  S refers to it. If S goes out of scope, its queue stays in the table
   --  and continues to receive messages. A Reliable queue then fills, and
   --  Publish blocks.
   procedure Create_Subscriber (S : in out Subscriber)
     with Pre  => Subscriber_Count < Max_Subscribers
                  and then not Is_Registered (S),
          Post => Subscriber_Count = Subscriber_Count'Old + 1
                  and then Is_Registered (S);

   --  Removes the oldest message from S and returns it in Msg. If S is
   --  empty, Receive blocks until a message arrives. Receive has no
   --  timeout.
   procedure Receive (S : in out Subscriber; Msg : out Message_Type)
     with Pre => Is_Registered (S);

   --  Same as Receive, but does not block. If S is empty, Success is
   --  False and Msg is not set.
   procedure Try_Receive
     (S       : in out Subscriber;
      Msg     : out Message_Type;
      Success : out Boolean)
     with Pre => Is_Registered (S);

   --  Number of messages in the queue of S.
   function Pending (S : Subscriber) return Natural;

   --  Number of messages that the queue of S has dropped since startup.
   --  This value is always 0 for a Reliable subscriber. This is the
   --  check for design rule 2.
   function Dropped (S : Subscriber) return Natural;

private

   --  Ring is here, not in the body. The elaboration of the queue table in
   --  the body needs the body of Ring. A nested instance in the body can
   --  elaborate too late.
   package Ring is new Beacon.Queue (Message_Type, Queue_Depth);

   --  Id is the index of the queue of S in the table. Id = 0 means that S
   --  is not registered.
   type Subscriber (Mode : Delivery_Mode) is limited record
      Id : Natural range 0 .. Max_Subscribers := 0;
   end record;

   type Publisher is limited record
      Created : Boolean := False;
   end record;

end Beacon.Topic;
