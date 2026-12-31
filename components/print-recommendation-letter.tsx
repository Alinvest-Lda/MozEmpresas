"use client";

export function PrintRecommendationLetter() {
  return <button className="btn primary" type="button" onClick={() => window.print()}>Imprimir / Guardar como PDF</button>;
}
