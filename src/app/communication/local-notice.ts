/**
 * En segundo plano el socket sigue vivo un rato y el push ya avisa: sin esto saldría doble.
 * Una llamada se muestra siempre: perderla es peor que verla dos veces.
 */
export function showsLocalNotice(section: string, hidden: boolean, pushRegistered: boolean): boolean {
  return section === 'calls' || !hidden || !pushRegistered;
}
