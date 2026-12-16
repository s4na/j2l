export interface Mapping {
  action: string;
  function: string;
  inputs: { input: string; parameter: string }[];
}

// Return the DSL index for each parameter, consuming each binding once.
export function parameterOrder(mapping: Mapping, parameters: string[], inputs: string[]): number[] {
  const byInput = new Map(inputs.map((name, i) => [name, i]));
  const byParam = new Map<string, number>();
  if (!Array.isArray(mapping.inputs)) throw Error("入力の対応表が必要です");
  for (const { input, parameter } of mapping.inputs) {
    const i = byInput.get(input);
    if (!input || i === undefined) throw Error("未知または重複した入力 " + input);
    if (!parameter || byParam.has(parameter)) throw Error("無効または重複した引数 " + parameter);
    byParam.set(parameter, i);
    byInput.delete(input);
  }
  const order = parameters.map(name => {
    const i = byParam.get(name);
    if (i === undefined) throw Error(mapping.function + " の引数に対応する入力がありません " + name);
    byParam.delete(name);
    return i;
  });
  if (order.length !== inputs.length || byParam.size) {
    throw Error(mapping.function + " の入力と引数をすべて対応づけてください");
  }
  return order;
}
