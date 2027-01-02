/** Skills are written alike in profiles and opportunities, so that they can be matched. */
export function parseSkills(value: string, limit = 20) {
  const skills = value.split(",").map((skill) => skill.replace(/[{}"\\]/g, "").replace(/\s+/g, " ").trim().slice(0, 60)).filter(Boolean)
    .map((skill) => skill[0].toUpperCase() + skill.slice(1));
  return [...new Set(skills)].slice(0, limit);
}
