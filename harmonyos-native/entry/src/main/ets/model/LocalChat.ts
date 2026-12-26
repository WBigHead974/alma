// P0: local, append-only demonstration. Never use this instead of the network ledger.
export interface LocalMessage {
  sendKey: string
  text: string
}

export interface LocalChat {
  id: number
  project: string
  title: string
  messages: LocalMessage[]
}

export function appendLocal(chat: LocalChat, draft: string): LocalChat {
  const text = draft.trim()
  if (text.length === 0) {
    return chat
  }
  const message: LocalMessage = {
    sendKey: `demo:${chat.id}:${chat.messages.length + 1}`,
    text: text
  }
  return {
    id: chat.id,
    project: chat.project,
    title: chat.title === '新会话' && chat.messages.length === 0 ? text : chat.title,
    messages: [...chat.messages, message]
  }
}

export function filterLocal(chats: LocalChat[], project: string, query: string): LocalChat[] {
  const word = query.trim().toLowerCase()
  return chats.filter((chat: LocalChat) => {
    if (project !== '' && project !== chat.project) {
      return false
    }
    return word === '' || chat.project.toLowerCase().includes(word) ||
      chat.title.toLowerCase().includes(word) ||
      chat.messages.some((message: LocalMessage) => message.text.toLowerCase().includes(word))
  })
}
