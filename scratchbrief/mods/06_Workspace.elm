module Workspace exposing (directoryTree, directoryTreeFeed, readFile, readFileFeed, searchFiles, searchFilesFeed, grep, grepFeed, writeFile, editFile, createFile, createDirectory, renamePath, deletePath, findReplace, findReplaceFeed, applyReplace, fileInfo, fileInfoFeed, DirectoryTree, DirectoryTreeEntry, directoryTreeDecoder, encodeDirectoryTree, directoryTreeLive, directoryTreeOnce, ReadFile, readFileDecoder, encodeReadFile, readFileLive, readFileOnce, SearchFiles, searchFilesDecoder, encodeSearchFiles, searchFilesLive, searchFilesOnce, Grep, GrepFile, GrepFileMatch, grepDecoder, encodeGrep, grepLive, grepOnce, WriteFile, writeFileDecoder, encodeWriteFile, writeFileOnce, EditFile, editFileDecoder, encodeEditFile, editFileOnce, CreateFile, createFileDecoder, encodeCreateFile, createFileOnce, CreateDirectory, createDirectoryDecoder, encodeCreateDirectory, createDirectoryOnce, RenamePath, renamePathDecoder, encodeRenamePath, renamePathOnce, DeletePath, deletePathDecoder, encodeDeletePath, deletePathOnce, ApplyReplace, ApplyReplaceFile, applyReplaceDecoder, encodeApplyReplace, applyReplaceOnce, FileInfo, fileInfoDecoder, encodeFileInfo, fileInfoLive, fileInfoOnce)

{-| Files (workspace) (Other): the integration's calls over MCP.
-}

import Agent exposing (Task)
import Feed exposing (Feed)
import Json.Decode as Decode
import Json.Encode as Encode
import Live


{-| Every file and folder of the project in order, with its depth.

Only reads.
Arguments (Encode.object):
    none
Example answer (Decode.Value):
    {"root":"/private/var/folders/xx/n162h1791f59rpqs60m4f16c0000gn/T/teaide-eval-sqlgg-widge…","entries":[{"path":".gitignore","name":".gitignore","kind":"file","depth":0},{"path":"README.md","name":"README.md","kind":"file","depth":0}]}
-}
directoryTree : Encode.Value -> Task String Decode.Value
directoryTree arguments =
    Elm.Kernel.Agent.call "workspace.directory_tree" arguments


{-| Live data of directoryTree: it arrives again whenever it changes.
-}
directoryTreeFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
directoryTreeFeed arguments toMsg =
    Live.listen ("mcp:workspace/directory_tree?" ++ Encode.encode 0 arguments) toMsg


{-| The text of a project file.

Only reads.
Arguments (Encode.object):
    path : string - Path from the project root
-}
readFile : Encode.Value -> Task String Decode.Value
readFile arguments =
    Elm.Kernel.Agent.call "workspace.read_file" arguments


{-| Live data of readFile: it arrives again whenever it changes.
-}
readFileFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
readFileFeed arguments toMsg =
    Live.listen ("mcp:workspace/read_file?" ++ Encode.encode 0 arguments) toMsg


{-| Files whose name holds the letters of the query in order.

Only reads.
Arguments (Encode.object):
    query : string - Letters of the name
-}
searchFiles : Encode.Value -> Task String Decode.Value
searchFiles arguments =
    Elm.Kernel.Agent.call "workspace.search_files" arguments


{-| Live data of searchFiles: it arrives again whenever it changes.
-}
searchFilesFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
searchFilesFeed arguments toMsg =
    Live.listen ("mcp:workspace/search_files?" ++ Encode.encode 0 arguments) toMsg


{-| Matches of a text or regular expression in project files that git does not ignore, grouped by file, a page at a time: each match has its line, column, the text before it, the match and the text after it.

Only reads.
Arguments (Encode.object):
    pattern : string - Text to look for, on one line
    regex : boolean (optional) - Read the pattern as a regular expression (Perl syntax without lookaround or backreferences)
    ignoreCase : boolean (optional) - Match letters in either case
    wholeWord : boolean (optional) - Match only where the text stands between non-word characters
    include : string (optional) - Globs of files to search, comma-separated (src/**, *.ts); a glob without / matches at any depth
    exclude : string (optional) - Globs of files to skip, comma-separated
    cursor : integer (optional) - Where to go on: the previous answer's next; 0 by default
    limit : integer (optional) - Matches in one answer, 500 by default; the answer ends at a file's end
-}
grep : Encode.Value -> Task String Decode.Value
grep arguments =
    Elm.Kernel.Agent.call "workspace.grep" arguments


{-| Live data of grep: it arrives again whenever it changes.
-}
grepFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
grepFeed arguments toMsg =
    Live.listen ("mcp:workspace/grep?" ++ Encode.encode 0 arguments) toMsg


{-| Write the whole text of a project file; base is the sha256 of the text the edit started from, so that nobody else's edits are overwritten.

Changes data: a person confirms the call.
Arguments (Encode.object):
    path : string - Path from the project root
    text : string - The new text of the file
    base : string (optional) - sha256 (hex) of the text the edit started from
-}
writeFile : Encode.Value -> Task String Decode.Value
writeFile arguments =
    Elm.Kernel.Agent.call "workspace.write_file" arguments


{-| Replace ranges of a project file: each edit has line, column, endLine and endColumn (from 1, columns in characters, the end excluded) and newText; base is the sha256 of the text the edits were made against.

Changes data: a person confirms the call.
Arguments (Encode.object):
    path : string - Path from the project root
    edits : array - [{line, column, endLine, endColumn, newText}]
    base : string (optional) - sha256 (hex) of the text the edits were made against
-}
editFile : Encode.Value -> Task String Decode.Value
editFile arguments =
    Elm.Kernel.Agent.call "workspace.edit_file" arguments


{-| Create a new file; an existing one is left untouched.

Changes data: a person confirms the call.
Arguments (Encode.object):
    path : string - Path from the project root
    text : string (optional) - Initial text, empty by default
-}
createFile : Encode.Value -> Task String Decode.Value
createFile arguments =
    Elm.Kernel.Agent.call "workspace.create_file" arguments


{-| Create a folder together with any missing parents.

Changes data: a person confirms the call.
Arguments (Encode.object):
    path : string - Path from the project root
-}
createDirectory : Encode.Value -> Task String Decode.Value
createDirectory arguments =
    Elm.Kernel.Agent.call "workspace.create_directory" arguments


{-| Rename or move a file or folder within the project.

Changes data: a person confirms the call.
Arguments (Encode.object):
    from : string - What to rename
    to : string - The new path
-}
renamePath : Encode.Value -> Task String Decode.Value
renamePath arguments =
    Elm.Kernel.Agent.call "workspace.rename_path" arguments


{-| Move a file or folder to the trash in .teaide/trash (nothing is deleted for good).

Changes data: a person confirms the call.
Arguments (Encode.object):
    path : string - Path from the project root
-}
deletePath : Encode.Value -> Task String Decode.Value
deletePath arguments =
    Elm.Kernel.Agent.call "workspace.delete_path" arguments


{-| Show what replacing a text or regular expression in project files would change, without changing anything: the matches grouped by file with each one's replacement, and each file's version for apply_replace.

Only reads.
Arguments (Encode.object):
    pattern : string - Text to look for, on one line
    replacement : string - What to put instead; with regex, $1 to $9 and $& are the groups and the whole match
    paths : string (optional) - Files or folders to search: a JSON array of strings or one path per line; the whole project by default
    regex : boolean (optional) - Read the pattern as a regular expression (Perl syntax without lookaround or backreferences)
    ignoreCase : boolean (optional) - Match letters in either case
    wholeWord : boolean (optional) - Match only where the text stands between non-word characters
    include : string (optional) - Globs of files to search, comma-separated (src/**, *.ts); a glob without / matches at any depth
    exclude : string (optional) - Globs of files to skip, comma-separated
    cursor : integer (optional) - Where to go on: the previous answer's next; 0 by default
    limit : integer (optional) - Matches in one answer, 500 by default; the answer ends at a file's end
-}
findReplace : Encode.Value -> Task String Decode.Value
findReplace arguments =
    Elm.Kernel.Agent.call "workspace.find_replace" arguments


{-| Live data of findReplace: it arrives again whenever it changes.
-}
findReplaceFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
findReplaceFeed arguments toMsg =
    Live.listen ("mcp:workspace/find_replace?" ++ Encode.encode 0 arguments) toMsg


{-| Replace a text or regular expression in project files: in every file the query covers, or only in the files of only, each limited to some matches by their index from find_replace and refused when its version changed.

Changes data: a person confirms the call.
Arguments (Encode.object):
    pattern : string - Text to look for, on one line
    replacement : string - What to put instead; with regex, $1 to $9 and $& are the groups and the whole match
    paths : string (optional) - Files or folders to search: a JSON array of strings or one path per line; the whole project by default
    regex : boolean (optional) - Read the pattern as a regular expression (Perl syntax without lookaround or backreferences)
    ignoreCase : boolean (optional) - Match letters in either case
    wholeWord : boolean (optional) - Match only where the text stands between non-word characters
    include : string (optional) - Globs of files to search, comma-separated (src/**, *.ts); a glob without / matches at any depth
    exclude : string (optional) - Globs of files to skip, comma-separated
    only : array (optional) - [{path, version?, keep?: [index], skip?: [index]}]: the files to change, at the version find_replace gave, keeping or skipping matches by index
-}
applyReplace : Encode.Value -> Task String Decode.Value
applyReplace arguments =
    Elm.Kernel.Agent.call "workspace.apply_replace" arguments


{-| Size, line count, language, modification time and version (sha256) of a file.

Only reads.
Arguments (Encode.object):
    path : string - Path from the project root
-}
fileInfo : Encode.Value -> Task String Decode.Value
fileInfo arguments =
    Elm.Kernel.Agent.call "workspace.file_info" arguments


{-| Live data of fileInfo: it arrives again whenever it changes.
-}
fileInfoFeed : Encode.Value -> (Decode.Value -> msg) -> Sub msg
fileInfoFeed arguments toMsg =
    Live.listen ("mcp:workspace/file_info?" ++ Encode.encode 0 arguments) toMsg


-- Typed answers


{-| What directoryTree answers.
-}
type alias DirectoryTree =
    { root : String
    , entries : List DirectoryTreeEntry
    }


{-| A part of what directoryTree answers.
-}
type alias DirectoryTreeEntry =
    { path : String
    , name : String
    , kind : String
    , depth : Int
    }


{-| What directoryTree answers, as a Feed that arrives again whenever it changes.
-}
directoryTreeLive : Encode.Value -> (Feed DirectoryTree -> msg) -> Sub msg
directoryTreeLive typedArguments typedToMsg =
    directoryTreeFeed typedArguments (\typedValue -> typedToMsg (Feed.decode directoryTreeDecoder typedValue))


{-| Calls directoryTree once and hands its answer over as a Feed: Refused with the call's error, Garbled when it does not fit.
-}
directoryTreeOnce : Encode.Value -> (Feed DirectoryTree -> msg) -> Cmd msg
directoryTreeOnce typedArguments typedToMsg =
    Live.attempt (\typedAnswer -> typedToMsg (Feed.answered directoryTreeDecoder typedAnswer)) (directoryTree typedArguments)


{-| What readFile answers.
-}
type alias ReadFile =
    { path : String
    , language : String
    , text : String
    }


{-| What readFile answers, as a Feed that arrives again whenever it changes.
-}
readFileLive : Encode.Value -> (Feed ReadFile -> msg) -> Sub msg
readFileLive typedArguments typedToMsg =
    readFileFeed typedArguments (\typedValue -> typedToMsg (Feed.decode readFileDecoder typedValue))


{-| Calls readFile once and hands its answer over as a Feed: Refused with the call's error, Garbled when it does not fit.
-}
readFileOnce : Encode.Value -> (Feed ReadFile -> msg) -> Cmd msg
readFileOnce typedArguments typedToMsg =
    Live.attempt (\typedAnswer -> typedToMsg (Feed.answered readFileDecoder typedAnswer)) (readFile typedArguments)


{-| What searchFiles answers.
-}
type alias SearchFiles =
    { paths : List String
    }


{-| What searchFiles answers, as a Feed that arrives again whenever it changes.
-}
searchFilesLive : Encode.Value -> (Feed SearchFiles -> msg) -> Sub msg
searchFilesLive typedArguments typedToMsg =
    searchFilesFeed typedArguments (\typedValue -> typedToMsg (Feed.decode searchFilesDecoder typedValue))


{-| Calls searchFiles once and hands its answer over as a Feed: Refused with the call's error, Garbled when it does not fit.
-}
searchFilesOnce : Encode.Value -> (Feed SearchFiles -> msg) -> Cmd msg
searchFilesOnce typedArguments typedToMsg =
    Live.attempt (\typedAnswer -> typedToMsg (Feed.answered searchFilesDecoder typedAnswer)) (searchFiles typedArguments)


{-| What grep answers.
-}
type alias Grep =
    { files : List GrepFile
    , count : Int
    , searched : Int
    , total : Int
    , next : Maybe Int
    }


{-| A part of what grep answers.
-}
type alias GrepFile =
    { path : String
    , count : Int
    , matches : List GrepFileMatch
    }


{-| A part of what grep answers.
-}
type alias GrepFileMatch =
    { index : Int
    , line : Int
    , column : Int
    , before : String
    , text : String
    , after : String
    }


{-| What grep answers, as a Feed that arrives again whenever it changes.
-}
grepLive : Encode.Value -> (Feed Grep -> msg) -> Sub msg
grepLive typedArguments typedToMsg =
    grepFeed typedArguments (\typedValue -> typedToMsg (Feed.decode grepDecoder typedValue))


{-| Calls grep once and hands its answer over as a Feed: Refused with the call's error, Garbled when it does not fit.
-}
grepOnce : Encode.Value -> (Feed Grep -> msg) -> Cmd msg
grepOnce typedArguments typedToMsg =
    Live.attempt (\typedAnswer -> typedToMsg (Feed.answered grepDecoder typedAnswer)) (grep typedArguments)


{-| What writeFile answers.
-}
type alias WriteFile =
    { path : String
    , version : String
    }


{-| Calls writeFile once and hands its answer over as a Feed: Refused with the call's error, Garbled when it does not fit.
-}
writeFileOnce : Encode.Value -> (Feed WriteFile -> msg) -> Cmd msg
writeFileOnce typedArguments typedToMsg =
    Live.attempt (\typedAnswer -> typedToMsg (Feed.answered writeFileDecoder typedAnswer)) (writeFile typedArguments)


{-| What editFile answers.
-}
type alias EditFile =
    { path : String
    , version : String
    , edits : Int
    }


{-| Calls editFile once and hands its answer over as a Feed: Refused with the call's error, Garbled when it does not fit.
-}
editFileOnce : Encode.Value -> (Feed EditFile -> msg) -> Cmd msg
editFileOnce typedArguments typedToMsg =
    Live.attempt (\typedAnswer -> typedToMsg (Feed.answered editFileDecoder typedAnswer)) (editFile typedArguments)


{-| What createFile answers.
-}
type alias CreateFile =
    { path : String
    , version : String
    }


{-| Calls createFile once and hands its answer over as a Feed: Refused with the call's error, Garbled when it does not fit.
-}
createFileOnce : Encode.Value -> (Feed CreateFile -> msg) -> Cmd msg
createFileOnce typedArguments typedToMsg =
    Live.attempt (\typedAnswer -> typedToMsg (Feed.answered createFileDecoder typedAnswer)) (createFile typedArguments)


{-| What createDirectory answers.
-}
type alias CreateDirectory =
    { path : String
    }


{-| Calls createDirectory once and hands its answer over as a Feed: Refused with the call's error, Garbled when it does not fit.
-}
createDirectoryOnce : Encode.Value -> (Feed CreateDirectory -> msg) -> Cmd msg
createDirectoryOnce typedArguments typedToMsg =
    Live.attempt (\typedAnswer -> typedToMsg (Feed.answered createDirectoryDecoder typedAnswer)) (createDirectory typedArguments)


{-| What renamePath answers.
-}
type alias RenamePath =
    { from : String
    , to : String
    }


{-| Calls renamePath once and hands its answer over as a Feed: Refused with the call's error, Garbled when it does not fit.
-}
renamePathOnce : Encode.Value -> (Feed RenamePath -> msg) -> Cmd msg
renamePathOnce typedArguments typedToMsg =
    Live.attempt (\typedAnswer -> typedToMsg (Feed.answered renamePathDecoder typedAnswer)) (renamePath typedArguments)


{-| What deletePath answers.
-}
type alias DeletePath =
    { path : String
    , trash : String
    }


{-| Calls deletePath once and hands its answer over as a Feed: Refused with the call's error, Garbled when it does not fit.
-}
deletePathOnce : Encode.Value -> (Feed DeletePath -> msg) -> Cmd msg
deletePathOnce typedArguments typedToMsg =
    Live.attempt (\typedAnswer -> typedToMsg (Feed.answered deletePathDecoder typedAnswer)) (deletePath typedArguments)


{-| What applyReplace answers.
-}
type alias ApplyReplace =
    { files : List ApplyReplaceFile
    , count : Int
    }


{-| A part of what applyReplace answers.
-}
type alias ApplyReplaceFile =
    { path : String
    , count : Int
    , version : String
    }


{-| Calls applyReplace once and hands its answer over as a Feed: Refused with the call's error, Garbled when it does not fit.
-}
applyReplaceOnce : Encode.Value -> (Feed ApplyReplace -> msg) -> Cmd msg
applyReplaceOnce typedArguments typedToMsg =
    Live.attempt (\typedAnswer -> typedToMsg (Feed.answered applyReplaceDecoder typedAnswer)) (applyReplace typedArguments)


{-| What fileInfo answers.
-}
type alias FileInfo =
    { path : String
    , size : Int
    , lines : Int
    , language : String
    , modified : String
    , version : String
    }


{-| What fileInfo answers, as a Feed that arrives again whenever it changes.
-}
fileInfoLive : Encode.Value -> (Feed FileInfo -> msg) -> Sub msg
fileInfoLive typedArguments typedToMsg =
    fileInfoFeed typedArguments (\typedValue -> typedToMsg (Feed.decode fileInfoDecoder typedValue))


{-| Calls fileInfo once and hands its answer over as a Feed: Refused with the call's error, Garbled when it does not fit.
-}
fileInfoOnce : Encode.Value -> (Feed FileInfo -> msg) -> Cmd msg
fileInfoOnce typedArguments typedToMsg =
    Live.attempt (\typedAnswer -> typedToMsg (Feed.answered fileInfoDecoder typedAnswer)) (fileInfo typedArguments)
