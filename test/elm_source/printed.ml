open Elm_source

let print declarations =
  print_string
    (File.print
       {
         name = Module_name.known "Shown";
         exposing = Only (Build.exposed_open "Use", [ Build.exposed_value "set"; Build.exposed_type "Feed" ]);
         doc = Some "A module. Its doc may say -} and {- safely.";
         imports = [ Build.import ~exposing:(Only (Build.exposed_type "Task", [])) "Agent"; Build.import ~alias:"Decode" "Json.Decode" ];
         declarations;
       })

let%expect_test "a custom type, a case in a record, and a kernel call that keeps its name on its line" =
  print
    [
      Custom
        {
          doc = Some "Which server runs.";
          name = Upper.known "Use";
          constructors = ({ name = Upper.known "Demo"; arguments = [] }, [ { name = Upper.known "Off"; arguments = [ Build.named "Maybe" [ Build.named "Int" [] ] ] } ]);
        };
      Value
        {
          doc = None;
          annotation = Some (Build.arrows [ Build.named "Use" [] ] (Build.named "Task" [ Build.named "String" []; Unit ]));
          name = Lower.known "set";
          arguments = [ Build.bound "use" ];
          body =
            Build.apply (Build.value "Elm.Kernel.Agent" "call")
              [
                String "integration.set";
                Record
                  [
                    (Lower.known "line", String "a \"quoted\"\nline with a ` backtick");
                    (Lower.known "use", Case (Build.variable "use", (Build.matching "Demo" [], String "demo"), [ (Build.matching "Off" [ Anything ], Int (-1)) ]));
                  ];
              ];
        };
      Comment "Typed answers";
    ];
  [%expect {|
    module Shown exposing (Use(..), set, Feed)

    {-| A module. Its doc may say - } and { - safely.
    -}

    import Agent exposing (Task)
    import Json.Decode as Decode


    {-| Which server runs.
    -}
    type Use
        = Demo
        | Off (Maybe Int)


    set : Use -> Task String ()
    set use =
        Elm.Kernel.Agent.call "integration.set"
            { line = "a \"quoted\"\nline with a \u{0060} backtick"
            , use =
                case use of
                    Demo ->
                        "demo"

                    Off _ ->
                        (-1)
            }


    -- Typed answers
    |}]

let%expect_test "a pipeline, a lambda over lines, a let and a long list" =
  print
    [
      Value
        {
          doc = Some "Reads a field that may be missing.";
          annotation = None;
          name = Lower.known "optional";
          arguments = [ Build.bound "key" ];
          body =
            Pipe
              ( Build.value "Decode" "value",
                Build.apply (Build.value "Decode" "andThen")
                  [
                    Lambda
                      ( Build.bound "object",
                        [],
                        Let
                          ( (Lower.known "found", Build.apply (Build.value "Decode" "field") [ Build.variable "key"; Build.value "Decode" "value" ]),
                            [],
                            Case
                              ( Build.apply (Build.value "Decode" "decodeValue") [ Build.variable "found"; Build.variable "object" ],
                                (Build.matching "Ok" [ Anything ], Build.apply (Build.value "Decode" "succeed") [ Build.constructor "True" ]),
                                [ (Build.matching "Err" [ Anything ], Build.apply (Build.value "Decode" "succeed") [ Build.constructor "False" ]) ] ) ) );
                  ],
                [ Build.apply (Build.value "Decode" "map") [ Build.variable "identity" ] ] );
        };
      Value
        {
          doc = None;
          annotation = None;
          name = Lower.known "names";
          arguments = [];
          body = List (List.init 8 (fun index -> Expr.Tuple (String ("a fairly long name number " ^ string_of_int index), Float (Option.get (Expr.Finite.of_float (float_of_int index /. 4.))), None)));
        };
    ];
  [%expect {|
    module Shown exposing (Use(..), set, Feed)

    {-| A module. Its doc may say - } and { - safely.
    -}

    import Agent exposing (Task)
    import Json.Decode as Decode


    {-| Reads a field that may be missing.
    -}
    optional key =
        Decode.value
            |> Decode.andThen
                (\object ->
                    let
                        found =
                            Decode.field key Decode.value
                    in
                    case Decode.decodeValue found object of
                        Ok _ ->
                            Decode.succeed True

                        Err _ ->
                            Decode.succeed False
                )
            |> Decode.map identity


    names =
        [ ( "a fairly long name number 0", 0.0 )
        , ( "a fairly long name number 1", 0.25 )
        , ( "a fairly long name number 2", 0.5 )
        , ( "a fairly long name number 3", 0.75 )
        , ( "a fairly long name number 4", 1.0 )
        , ( "a fairly long name number 5", 1.25 )
        , ( "a fairly long name number 6", 1.5 )
        , ( "a fairly long name number 7", 1.75 )
        ]
    |}]
