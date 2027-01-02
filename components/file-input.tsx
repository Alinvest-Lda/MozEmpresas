"use client";

import { useEffect, useRef, useState, type InputHTMLAttributes } from "react";

type Props = Omit<InputHTMLAttributes<HTMLInputElement>, "type"> & {
  /** The file leaves at once, so its name is never left on the field. */
  immediate?: boolean;
};

/** The one file field: its texts are in Portuguese whatever the language of the browser. */
export function FileInput({ immediate = false, onChange, ...props }: Props) {
  const ref = useRef<HTMLInputElement>(null);
  const [chosen, setChosen] = useState("");
  useEffect(() => {
    const form = ref.current?.form;
    const clear = () => setChosen("");
    form?.addEventListener("reset", clear);
    return () => form?.removeEventListener("reset", clear);
  }, []);
  return (
    <span className="file-field">
      <input {...props} ref={ref} type="file" onChange={(event) => {
        const files = Array.from(event.currentTarget.files ?? []);
        if (!immediate) setChosen(files.length > 1 ? `${files.length} ficheiros escolhidos` : files[0]?.name ?? "");
        onChange?.(event);
      }} />
      <span className="file-field-button" aria-hidden="true">{props.multiple ? "Escolher ficheiros" : "Escolher ficheiro"}</span>
      <span className="file-field-name" aria-hidden="true">{chosen || "Nenhum ficheiro escolhido"}</span>
    </span>
  );
}
