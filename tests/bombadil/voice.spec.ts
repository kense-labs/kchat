import { eventually, now, next, type Formula } from "@antithesishq/bombadil";
import { actions, extract, integer } from "@antithesishq/bombadil/external";

type State = {counts:number[], last:number, staged:number, submitted:number};
const snapshot = extract((s:State) => s);
const labels = ["tap", "hold", "slideCancel", "slideBack", "focusLost", "dictate", "cancelOpening"];
const done = (s:State) => s.counts.length === labels.length && s.counts.every(n => n === 2);
export const exercise = actions(() => {
  const {counts} = snapshot.current;
  const lap = Math.min(...counts);
  return labels.flatMap((name,id) => counts[id] === lap ?
    [{Voice:{name,id,scale:lap === 0 ? 1 : 2,duration:integer([700,2500])}}] : []);
});
export const coverage = eventually(() => done(snapshot.current));
function check(): Formula {
  return now(() => {
    const s = snapshot.current;
    const sent = s.last === 0 || s.last === 1 || (s.last === 3 && s.counts[3] === 1);
    if (s.submitted !== Number(sent) || s.staged !== ([0,1,3].includes(s.last) ? 1 : 0)) return false;
    return done(s) ? true : next(check);
  });
}
export const behavior = check();
