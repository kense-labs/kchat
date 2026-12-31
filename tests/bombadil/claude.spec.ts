import { eventually, now, next, type Formula } from "@antithesishq/bombadil";
import { actions, extract, integer } from "@antithesishq/bombadil/external";

type State = {
  counts: number[], last: number, variant: number, clicks: number, nodes: number,
  ok: boolean, busy: boolean, dirty: boolean
};
const snapshot = extract((s: State) => s);
export const exercise = actions(() => snapshot.current.last === -1 ?
  [{Workspace:{name:"claude",id:80,variant:integer([0,9])}}] : []);
export const coverage = eventually(() => snapshot.current.last === 80);
function check(): Formula {
  return now(() => {
    const s = snapshot.current;
    return s.last === -1 ? next(check) :
      s.last === 80 && s.ok && !s.dirty && !s.busy && s.counts[80] === 1 && s.clicks >= 10;
  });
}
export const behavior = check();
