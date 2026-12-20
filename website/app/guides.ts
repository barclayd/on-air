import { routes } from './routes.ts'

export const origin = 'https://useonair.app'
export const downloadUrl = 'https://github.com/barclayd/on-air/releases/latest/download/On-Air.dmg'
export const guides = [
  {
    slug: 'mac-dictation-openai-key',
    topic: 'Getting started',
    title: 'Set up Mac dictation with your own OpenAI key',
    description:
      'Install On Air, connect your OpenAI API key and paste your first sentence. Learn what leaves your Mac and how billing works.',
  },
  {
    slug: 'dictate-coding-prompts',
    topic: 'Workflow',
    title: 'Dictate coding prompts into Codex and Cursor',
    description:
      'Combine typed identifiers with spoken instructions. Try a debugging task and check the three details most likely to change what an agent does.',
  },
  {
    slug: 'compare-dictation-models',
    topic: 'Accuracy',
    title: 'Which dictation model works best for your voice?',
    description:
      'Compare GPT Live Transcribe, GPT Transcribe and GPT-6.3 Astra on the same recording. Check meaning, word errors and time to final text.',
  },
  {
    slug: 'on-air-vs-wispr-flow',
    topic: 'Comparison',
    title: 'On Air vs Wispr Flow for Mac',
    description:
      'Compare setup, billing, model choice and cloud processing before you pick a dictation app for your Mac.',
  },
] as const
export type Guide = (typeof guides)[number]
export const guidePath = (guide: Guide) => routes.guide.href({ slug: guide.slug })

export const pages = [
  routes.home.href(),
  routes.guides.href(),
  ...guides.map(guidePath),
  routes.privacy.href(),
]
