// What a live turn would take, from its estimated tokens and the model it runs on: the command starting (`claude -p`),
// the time to its first token, and its visible output at the model family's pace. Thinking is not counted. The rates
// are assumptions, set from the dogfood run (D54: a 64k-token Opus turn writing a 3k-token module took about 80 s);
// recordings of live runs calibrate them.
export const paces = [
  { family: "claude-haiku", prefill: 25000, decode: 160 },
  { family: "claude-sonnet", prefill: 12000, decode: 80 },
  { family: "claude-opus", prefill: 8000, decode: 50 },
];

export const goalModel = "claude-opus-5-5";
export const started = 4;
export const firstToken = 1;

export const paceOf = (model) => paces.find((pace) => (model ?? goalModel).includes(pace.family)) ?? paces.at(-1);

export const secondsOf = (turn) => {
  const pace = paceOf(turn.model);
  return started + firstToken + turn.input / pace.prefill + turn.output / pace.decode;
};

export const liveSeconds = (turns) => Math.round(turns.reduce((sum, turn) => sum + secondsOf(turn), 0) * 10) / 10;
