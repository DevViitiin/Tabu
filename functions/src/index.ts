// functions/src/index.ts
import { onSchedule }                        from "firebase-functions/v2/scheduler";
import { onCall, HttpsError, onRequest } from "firebase-functions/v2/https";
import { onValueWritten, onValueCreated }    from "firebase-functions/v2/database";
import { initializeApp }                     from "firebase-admin/app";
import { Database, getDatabase, ServerValue }          from "firebase-admin/database";
import { getAuth }                           from "firebase-admin/auth";
import { getMessaging }                      from "firebase-admin/messaging";
import * as nodemailer                        from "nodemailer";

initializeApp();

// ══════════════════════════════════════════════════════════════════════════════
//  TIPOS
// ══════════════════════════════════════════════════════════════════════════════
type AcaoTipo =
  | "advertencia"
  | "suspensao"
  | "banimento"
  | "remover_conteudo"
  | "ignorar";

type DenunciaTipo = "posts" | "stories" | "users" | "chats";

interface ProcessarDenunciaData {
  denunciaId:       string;
  denunciaTipo:     DenunciaTipo;
  acao:             AcaoTipo;
  motivoAdmin?:     string;
  artigoViolado?:   string;
  suspensaoInicio?: number;
  suspensaoFim?:    number;
}

interface Denuncia {
  reporter_uid?:    string;
  reporter_id?:     string;
  post_owner_id?:   string;
  story_owner_id?:  string;
  reported_uid?:    string;
  reported_user_id?: string;
  post_id?:         string;
  story_id?:        string;
  chat_id?:         string;
  motivo_label?:    string;
  motivo?:          string;
  artigo?:          string;
  status?:          string;
}

interface Penalidade {
  protocolo:         string;
  acao:              AcaoTipo;
  motivo:            string;
  motivo_admin:      string;
  artigo_violado:    string;
  aplicada_em:       number;
  aplicada_por:      string;
  denuncia_id:       string;
  denuncia_tipo:     DenunciaTipo;
  tipo?:             string;
  suspensao_inicio?: number;
  suspensao_fim?:    number;
  conteudo_removido?: string;
  conteudo_tipo?:    string;
  vista?:            boolean;
}

interface UserSuspenso {
  suspenso?:     boolean;
  suspensao_fim?: number;
}

interface NotifData {
  recipient_uid:  string;
  type:           string;
  title:          string;
  body:           string;
  actor_uid?:     string;
  actor_name?:    string;
  actor_avatar?:  string;
  target_id?:     string;
  target_type?:   string;
  created_at:     number;
  read:           boolean;
  count:          number;
  actor_uids:     string[];
}

// ══════════════════════════════════════════════════════════════════════════════
//  CONFIGURAÇÃO DE LIMITES DE NOTIFICAÇÃO
// ══════════════════════════════════════════════════════════════════════════════
const MAX_DAILY           = 8;
const FOLLOW_GROUP_SIZE   = 3;
const LIKE_GROUP_SIZE     = 5;
const MAX_FOLLOW_PER_DAY  = 2;
const MAX_LIKE_PER_DAY    = 3;
const MAX_COMMENT_PER_DAY = 8;

// ══════════════════════════════════════════════════════════════════════════════
//  HELPERS — FORMATAÇÃO
// ══════════════════════════════════════════════════════════════════════════════
function formatarData(ms: number): string {
  return new Date(ms).toLocaleDateString("pt-BR", {
    day: "2-digit", month: "long", year: "numeric",
    hour: "2-digit", minute: "2-digit",
    timeZone: "America/Sao_Paulo",
  });
}

function formatarDataCurta(ms: number): string {
  return new Date(ms).toLocaleDateString("pt-BR", {
    day: "2-digit", month: "long", year: "numeric",
    timeZone: "America/Sao_Paulo",
  });
}

// functions/src/index.ts

// ══════════════════════════════════════════════════════════════════════════════
//  INSCRIÇÃO AUTOMÁTICA AO SALVAR FCM TOKEN (BACKUP)
//  Garante que todo usuário com token seja inscrito automaticamente
// ══════════════════════════════════════════════════════════════════════════════

export const inscreverEmTopicosAoSalvarToken = onValueWritten(
  { ref: "Users/{uid}/fcmToken", region: "us-central1" },
  async (event) => {
    const { uid } = event.params;
    const token = event.data.after.val() as string | null;

    // Se o token foi removido, não faz nada
    if (!token) {
      console.log(`[inscreverEmTopicos] Token removido para uid=${uid}`);
      return null;
    }

    try {
      // Inscreve no tópico de festas
      await getMessaging().subscribeToTopic([token], "novas_festas");
      console.log(`[inscreverEmTopicos] uid=${uid} inscrito em novas_festas`);
    } catch (err) {
      console.error(`[inscreverEmTopicos] Erro para uid=${uid}:`, err);
    }

    return null;
  }
);

// ══════════════════════════════════════════════════════════════════════════════
//  NOTIFICAR NOVA FESTA (ATUALIZADA COM VALIDAÇÕES)
// ══════════════════════════════════════════════════════════════════════════════

export const notificarNovaFesta = onValueCreated(
  { ref: "Festas/{festaId}", region: "us-central1" },
  async (event) => {
    const { festaId } = event.params;
    const festa = event.data.val() as {
      creator_uid?: string;
      creatorId?:   string;
      user_uid?:    string;
      name?:        string;
      nome?:        string;
      status?:      string;
      local?:       string;
      latitude?:    number;
      data_inicio?: number;
      dataInicio?:  number;
    } | null;

    if (!festa) {
      console.log(`[notificarNovaFesta] Festa ${festaId} sem dados`);
      return null;
    }

    // ── VALIDAÇÕES ────────────────────────────────────────────────────────

    // 1. Status deve ser "ativa"
    if (festa.status && festa.status !== "ativa") {
      console.log(`[notificarNovaFesta] Festa ${festaId} não está ativa (status: ${festa.status})`);
      return null;
    }

    // 2. Deve ter criador
    const creatorUid = festa.creator_uid ?? festa.creatorId ?? festa.user_uid;
    if (!creatorUid) {
      console.log(`[notificarNovaFesta] Festa ${festaId} sem criador`);
      return null;
    }

    // 3. Deve ter nome
    const festaName = festa.name ?? festa.nome;
    if (!festaName || festaName.trim() === "") {
      console.log(`[notificarNovaFesta] Festa ${festaId} sem nome`);
      return null;
    }

    // 4. (OPCIONAL) Validar se tem local OU se é no futuro
    // Descomente se quiser que só festas com local sejam notificadas:
    // if (!festa.local && !festa.latitude) {
    //   console.log(`[notificarNovaFesta] Festa ${festaId} sem local definido`);
    //   return null;
    // }

    // 5. Validar se a data de início não é passada
    const dataInicio = festa.data_inicio ?? festa.dataInicio;
    if (dataInicio && dataInicio < Date.now()) {
      console.log(`[notificarNovaFesta] Festa ${festaId} já passou (data: ${dataInicio})`);
      return null;
    }

    // ── BUSCA NOME DO CRIADOR ─────────────────────────────────────────────

    const creatorNome = await getNome(creatorUid);
    const body = `${creatorNome} criou a festa "${festaName}"`;

    // ── ENVIA NOTIFICAÇÃO VIA TÓPICO FCM ──────────────────────────────────

    try {
      await getMessaging().send({
        topic: "novas_festas",
        notification: {
          title: "🎉 NOVA FESTA",
          body,
        },
        data: {
          type:       "party",
          targetId:   festaId,
          targetType: "party",
          actorUid:   creatorUid,
        },
        android: {
          priority: "high",
          notification: {
            sound: "default",
            channelId: "festas_channel", // Canal customizado (opcional)
          },
        },
        apns: {
          payload: {
            aps: {
              sound: "default",
              badge: 1,
            },
          },
        },
      });

      console.log(`[notificarNovaFesta] ✅ Notificação enviada para festa ${festaId}`);
    } catch (err) {
      console.error(`[notificarNovaFesta] ❌ Erro ao enviar notificação:`, err);
    }

    return null;
  }
);

// ══════════════════════════════════════════════════════════════════════════════
//  MIGRAÇÃO: INSCREVER USUÁRIOS EXISTENTES (EXECUTAR UMA VEZ)
//  Callable function para admins migrarem usuários antigos
// ══════════════════════════════════════════════════════════════════════════════

export const migrarInscricoesTopicos = onRequest(
  { region: "us-central1" },
  async (req, res) => {
    const db = getDatabase();

    console.log(`[migrarInscricoes] Iniciando migração...`);

    try {
      const usersSnap = await db.ref("Users").get();
      
      if (!usersSnap.exists()) {
        res.json({ sucesso: true, total: 0, mensagem: "Nenhum usuário encontrado" });
        return;
      }

      const tokens: string[] = [];

      usersSnap.forEach((child) => {
        const user = child.val() as { fcmToken?: string };
        if (user.fcmToken && typeof user.fcmToken === "string") {
          tokens.push(user.fcmToken);
        }
      });

      console.log(`[migrarInscricoes] Encontrados ${tokens.length} tokens`);

      if (tokens.length === 0) {
        res.json({ sucesso: true, total: 0, mensagem: "Nenhum token FCM encontrado" });
        return;
      }

      const batches: string[][] = [];
      for (let i = 0; i < tokens.length; i += 1000) {
        batches.push(tokens.slice(i, i + 1000));
      }

      let inscrito = 0;

      for (let i = 0; i < batches.length; i++) {
        const batch = batches[i];
        try {
          await getMessaging().subscribeToTopic(batch, "novas_festas");
          inscrito += batch.length;
          console.log(`[migrarInscricoes] Batch ${i + 1}/${batches.length}: ${inscrito}/${tokens.length} inscritos`);
        } catch (err) {
          console.error(`[migrarInscricoes] Erro no batch ${i + 1}:`, err);
        }
      }

      console.log(`[migrarInscricoes] ✅ Migração concluída: ${inscrito}/${tokens.length} inscritos`);

      res.json({
        sucesso: true,
        total: inscrito,
        totalTokens: tokens.length,
        mensagem: `${inscrito} usuários inscritos com sucesso no tópico 'novas_festas'`,
      });

    } catch (error) {
      console.error("[migrarInscricoes] Erro fatal:", error);
      res.status(500).json({
        sucesso: false,
        mensagem: "Erro ao processar migração.",
        erro: String(error),
      });
    }
  }
);
// ══════════════════════════════════════════════════════════════════════════════
//  CLOUD FUNCTION: ON USER BLOCKED
//  
//  Trigger: Quando um usuário bloqueia outro no nó Blocked/{blockerUid}/{blockedUid}
//  Ação:
//    1. Bloqueia o chat existente entre eles (marca block_dialog: true)
//    2. Remove solicitações de chat pendentes de ambos os lados
//    3. Limpa UserChatRequests de ambos
//    4. Recalcula unreadChatsCount de ambos
// ══════════════════════════════════════════════════════════════════════════════

// ══════════════════════════════════════════════════════════════════════════════
//  CLOUD FUNCTION: ON USER BLOCKED  (PATCH — substitui a versão anterior)
//
//  Trigger: Users/{blockerUid}/blocked_users/{blockedUid}  (onValueCreated)
//  Ações:
//    1. Marca block_dialog: true no chat entre os dois
//    2. Remove solicitações de chat pendentes em ambas as direções
//    3. Limpa UserChatRequests de ambos para o chatId
//    4. Recalcula unreadChatsCount de ambos
// ══════════════════════════════════════════════════════════════════════════════

export const onUserBlocked = onValueCreated(
  { ref: "Users/{blockerUid}/blocked_users/{blockedUid}", region: "us-central1" },
  async (event) => {
    const { blockerUid, blockedUid } = event.params;
    const db = getDatabase();

    console.log(`[onUserBlocked] ${blockerUid} bloqueou ${blockedUid}`);

    // ── 1. MONTA ID DO CHAT (formato ordenado) ────────────────────────────
    const ids    = [blockerUid, blockedUid].sort();
    const chatId = `${ids[0]}_${ids[1]}`;

    const updates: Record<string, unknown> = {};

    // ── 2. BLOQUEIA O CHAT SE EXISTIR ─────────────────────────────────────
    const chatSnap = await db.ref(`Chats/${chatId}`).get();
    if (chatSnap.exists()) {
      updates[`Chats/${chatId}/block_dialog`] = true;
      console.log(`[onUserBlocked] Chat ${chatId} marcado como bloqueado`);
    }

    // ── 3. REMOVE SOLICITAÇÕES DE CHAT PENDENTES ──────────────────────────
    const [requestsAtoB, requestsBtoA] = await Promise.all([
      db.ref("ChatRequests").orderByChild("from_uid").equalTo(blockerUid).get(),
      db.ref("ChatRequests").orderByChild("from_uid").equalTo(blockedUid).get(),
    ]);

    let removedRequests = 0;

    if (requestsAtoB.exists()) {
      requestsAtoB.forEach((child) => {
        const req = child.val() as { to_uid?: string; status?: string };
        if (req.to_uid === blockedUid && req.status === "pending") {
          updates[`ChatRequests/${child.key}`] = null;
          removedRequests++;
        }
      });
    }

    if (requestsBtoA.exists()) {
      requestsBtoA.forEach((child) => {
        const req = child.val() as { to_uid?: string; status?: string };
        if (req.to_uid === blockerUid && req.status === "pending") {
          updates[`ChatRequests/${child.key}`] = null;
          removedRequests++;
        }
      });
    }

    console.log(`[onUserBlocked] ${removedRequests} solicitações removidas`);

    // ── 4. LIMPA UserChatRequests DE AMBOS OS LADOS ───────────────────────
    //  NÃO removemos o chatId dos UserChatRequests — apenas marcamos o chat
    //  como bloqueado. Remover causaria sumiço completo da conversa na lista,
    //  mas o design espera que ela apareça na seção "Bloqueados".
    //  (Se quiser sumir completamente, descomente as duas linhas abaixo.)
    // updates[`UserChatRequests/${blockerUid}/${chatId}`] = null;
    // updates[`UserChatRequests/${blockedUid}/${chatId}`]  = null;

    // ── 5. APLICA UPDATES ──────────────────────────────────────────────────
    if (Object.keys(updates).length > 0) {
      await db.ref().update(updates);
      console.log(
        `[onUserBlocked] ${Object.keys(updates).length} atualizações aplicadas`,
      );
    }

    // ── 6. RECALCULA BADGES DE AMBOS ──────────────────────────────────────
    await Promise.all([
      recalcUnreadChatsCount(blockerUid),
      recalcUnreadChatsCount(blockedUid),
    ]);

    console.log("[onUserBlocked] Bloqueio processado com sucesso");
    return null;
  },
);

// functions/src/index.ts (adicionar ao arquivo existente)

// ══════════════════════════════════════════════════════════════════════════════
//  CLOUD FUNCTION: ON USER UNBLOCKED
//
//  Trigger: Users/{blockerUid}/blocked_users/{blockedUid} (onValueDeleted)
//  Ações:
//    1. Remove block_dialog: true do chat entre os dois
//    2. Recalcula unreadChatsCount de ambos
// ══════════════════════════════════════════════════════════════════════════════

import { onValueDeleted } from "firebase-functions/v2/database";

export const onUserUnblocked = onValueDeleted(
  { ref: "Users/{blockerUid}/blocked_users/{blockedUid}", region: "us-central1" },
  async (event) => {
    const { blockerUid, blockedUid } = event.params;
    const db = getDatabase();

    console.log(`[onUserUnblocked] ${blockerUid} desbloqueou ${blockedUid}`);

    // ── 1. MONTA ID DO CHAT (formato ordenado) ────────────────────────────
    const ids    = [blockerUid, blockedUid].sort();
    const chatId = `${ids[0]}_${ids[1]}`;

    const updates: Record<string, unknown> = {};

    // ── 2. DESBLOQUEIA O CHAT SE EXISTIR ──────────────────────────────────
    const chatSnap = await db.ref(`Chats/${chatId}`).get();
    if (chatSnap.exists()) {
      const chat = chatSnap.val() as { block_dialog?: boolean };
      
      if (chat.block_dialog === true) {
        // Remove o bloqueio do chat
        updates[`Chats/${chatId}/block_dialog`] = null;
        console.log(`[onUserUnblocked] Chat ${chatId} desbloqueado`);
      }
    }

    // ── 3. LIMPA blocked_by (índice inverso) ──────────────────────────────
    updates[`blocked_by/${blockedUid}/${blockerUid}`] = null;

    // ── 4. APLICA UPDATES ──────────────────────────────────────────────────
    if (Object.keys(updates).length > 0) {
      await db.ref().update(updates);
      console.log(
        `[onUserUnblocked] ${Object.keys(updates).length} atualizações aplicadas`,
      );
    }

    // ── 5. RECALCULA BADGES DE AMBOS ──────────────────────────────────────
    await Promise.all([
      recalcUnreadChatsCount(blockerUid),
      recalcUnreadChatsCount(blockedUid),
    ]);

    console.log("[onUserUnblocked] Desbloqueio processado com sucesso");
    return null;
  },
);
// ─────────────────────────────────────────────────────────────────────────────
//  recalcUnreadChatsCount  — versão corrigida
//  Usa UserChatRequests (não UserChats) para encontrar os chatIds do usuário
// ─────────────────────────────────────────────────────────────────────────────
async function recalcUnreadChatsCount(uid: string): Promise<void> {
  const db = getDatabase();

  try {
    // UserChatRequests/{uid} = { chatId: "accepted" | "pending" | ... }
    const userChatsSnap = await db.ref(`UserChatRequests/${uid}`).get();

    if (!userChatsSnap.exists()) {
      await db.ref(`Users/${uid}/unreadChatsCount`).set(0);
      return;
    }

    const chatData = userChatsSnap.val() as Record<string, string>;
    // Conta apenas chats aceitos
    const chatIds = Object.keys(chatData).filter(
      (chatId) => chatData[chatId] === "accepted",
    );

    if (chatIds.length === 0) {
      await db.ref(`Users/${uid}/unreadChatsCount`).set(0);
      return;
    }

    // Busca unreadCount de cada chat
    const unreadSnaps = await Promise.all(
      chatIds.map((chatId) =>
        db.ref(`Chats/${chatId}/unreadCount/${uid}`).get(),
      ),
    );

    // Conta chats com pelo menos 1 mensagem não lida
    const count = unreadSnaps.reduce((acc, snap) => {
      const val = snap.val();
      return acc + (typeof val === "number" && val > 0 ? 1 : 0);
    }, 0);

    await db.ref(`Users/${uid}/unreadChatsCount`).set(count);
    console.log(
      `[recalcUnreadChatsCount] uid=${uid} → ${count} chats não lidos`,
    );
  } catch (err) {
    console.error(
      `[recalcUnreadChatsCount] Erro ao recalcular para uid=${uid}:`,
      err,
    );
  }
}
// ══════════════════════════════════════════════════════════════════════════════
//  HELPERS — EMAIL BASE
// ══════════════════════════════════════════════════════════════════════════════
const getTransporter = (): nodemailer.Transporter =>
  nodemailer.createTransport({
    service: "gmail",
    auth: {
      user: process.env.EMAIL_USER ?? "",
      pass: process.env.EMAIL_PASS ?? "",
    },
  });

function baseTemplate(opts: {
  accentColor: string;
  badgeLabel:  string;
  titulo:      string;
  subtitulo:   string;
  corpo:       string;
  protocolo?:  string;
  agora:       number;
}): string {
  const { accentColor, badgeLabel, titulo, subtitulo, corpo, protocolo, agora } = opts;
  return `
<!DOCTYPE html>
<html lang="pt-BR">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>${titulo}</title>
  <style>
    @import url('https://fonts.googleapis.com/css2?family=Space+Mono:wght@400;700&family=Syne:wght@700;800&display=swap');
    * { margin: 0; padding: 0; box-sizing: border-box; }
    body { background: #07000F; font-family: 'Space Mono', monospace; color: #fff; -webkit-text-size-adjust: 100%; }
    .wrap  { max-width: 620px; margin: 0 auto; padding: 32px 16px 48px; }
    .neon  { height: 3px; width: 100%; background: linear-gradient(90deg,
               ${accentColor}33, ${accentColor}, #fff, ${accentColor}, ${accentColor}33); margin-bottom: 32px; }
    .badge { display: inline-block; background: ${accentColor}; padding: 4px 12px;
             font-size: 9px; font-weight: 700; letter-spacing: 3px; color: #fff; margin-bottom: 16px; }
    .logo  { font-family: 'Syne', sans-serif; font-size: 11px; letter-spacing: 6px;
             color: rgba(255,255,255,0.25); margin-bottom: 8px; }
    .titulo { font-family: 'Syne', sans-serif; font-size: 26px; letter-spacing: 4px;
              font-weight: 800; color: #fff; line-height: 1.2; margin-bottom: 6px; }
    .subtitulo { font-size: 9px; letter-spacing: 3px; color: rgba(255,255,255,0.3); margin-bottom: 32px; }
    .sep   { height: 1px; background: rgba(255,255,255,0.07); margin: 24px 0; }
    .card  { background: rgba(255,255,255,0.03); border: 1px solid rgba(255,255,255,0.08);
             padding: 24px; margin-bottom: 16px; }
    .card-accent { background: ${accentColor}0A; border: 1px solid ${accentColor}40; padding: 20px; margin-bottom: 16px; }
    .lbl   { font-size: 8px; font-weight: 700; letter-spacing: 2.5px; color: rgba(255,255,255,0.3);
             margin-bottom: 6px; display: block; }
    .val   { font-size: 13px; color: rgba(255,255,255,0.8); line-height: 1.7; }
    .chip  { display: inline-block; border: 1px solid ${accentColor}66; background: ${accentColor}15;
             padding: 4px 10px; font-size: 9px; font-weight: 700; letter-spacing: 1.5px; color: ${accentColor}; }
    .motivo-box { border-left: 2px solid ${accentColor}99; padding: 14px 16px; margin: 16px 0;
                  background: rgba(255,255,255,0.02); }
    .motivo-box p { font-size: 13px; line-height: 1.8; color: rgba(255,255,255,0.65); }
    .proto-box { background: ${accentColor}0D; border: 1px solid ${accentColor}55; padding: 18px 20px; margin: 16px 0; }
    .proto-lbl { font-size: 8px; font-weight: 700; letter-spacing: 3px; color: rgba(255,255,255,0.35); margin-bottom: 8px; }
    .proto-val { font-family: 'Syne', sans-serif; font-size: 20px; letter-spacing: 3px;
                 font-weight: 800; color: ${accentColor}; }
    .info-row  { display: flex; gap: 12px; margin-bottom: 10px; }
    .info-label { font-size: 8px; font-weight: 700; letter-spacing: 2px; color: rgba(255,255,255,0.25);
                  min-width: 90px; padding-top: 2px; }
    .info-value { font-size: 11px; color: rgba(255,255,255,0.65); line-height: 1.5; }
    .aviso { background: rgba(232,93,93,0.06); border: 1px solid rgba(232,93,93,0.3);
             padding: 14px 16px; margin: 16px 0; }
    .aviso p { font-size: 12px; line-height: 1.65; color: rgba(255,255,255,0.55); }
    .sucesso { background: rgba(76,175,80,0.06); border: 1px solid rgba(76,175,80,0.3);
               padding: 14px 16px; margin: 16px 0; }
    .sucesso p { font-size: 12px; line-height: 1.65; color: rgba(255,255,255,0.55); }
    .periodo { display: flex; gap: 0; margin: 16px 0; border: 1px solid ${accentColor}40; }
    .periodo-bloco { flex: 1; padding: 14px 16px; text-align: center; }
    .periodo-bloco:not(:last-child) { border-right: 1px solid ${accentColor}30; }
    .periodo-lbl { font-size: 7px; font-weight: 700; letter-spacing: 2px; color: ${accentColor}99; margin-bottom: 6px; }
    .periodo-val { font-size: 12px; font-weight: 700; color: rgba(255,255,255,0.8); line-height: 1.4; }
    .conseq { background: rgba(255,255,255,0.02); border: 1px solid rgba(255,255,255,0.06);
              padding: 16px; margin: 16px 0; }
    .conseq ul { list-style: none; padding: 0; }
    .conseq ul li { font-size: 11px; color: rgba(255,255,255,0.4); line-height: 1.8; padding-left: 14px; position: relative; }
    .conseq ul li::before { content: "—"; position: absolute; left: 0; color: ${accentColor}66; }
    .footer { border-top: 1px solid rgba(255,255,255,0.06); padding-top: 24px;
              margin-top: 32px; font-size: 9px; color: rgba(255,255,255,0.2); line-height: 2; }
    .footer a { color: ${accentColor}; text-decoration: none; }
    .destaque { color: ${accentColor}; }
    @media (max-width: 600px) {
      .wrap { padding: 20px 12px 40px; }
      .titulo { font-size: 20px; }
      .periodo { flex-direction: column; }
      .periodo-bloco:not(:last-child) { border-right: none; border-bottom: 1px solid ${accentColor}30; }
    }
  </style>
</head>
<body>
  <div class="wrap">
    <div class="neon"></div>
    <div class="logo">TABU · SISTEMA OFICIAL</div>
    <div class="badge">${badgeLabel}</div>
    <div class="titulo">${titulo}</div>
    <div class="subtitulo">${subtitulo}</div>
    ${corpo}
    ${protocolo ? `
    <div class="proto-box">
      <div class="proto-lbl">NÚMERO DE PROTOCOLO — GUARDE ESTA INFORMAÇÃO</div>
      <div class="proto-val">${protocolo}</div>
    </div>` : ""}
    <div class="footer">
      <p>E-mail automático gerado em <strong>${formatarData(agora)}</strong></p>
      <p>Este é um e-mail oficial do sistema Tabu. Não responda a este endereço diretamente.</p>
      <p>Dúvidas ou contestações: <a href="mailto:tabuadministrative@gmail.com">tabuadministrative@gmail.com</a></p>
      ${protocolo ? `<p>Informe sempre o protocolo <strong>${protocolo}</strong> em qualquer contato.</p>` : ""}
      <p style="margin-top:16px; color: rgba(255,255,255,0.1);">
        TABU BAR & LOUNGE · Plataforma de entretenimento noturno · Termos de Uso aplicáveis
      </p>
    </div>
  </div>
</body>
</html>`;
}

// ══════════════════════════════════════════════════════════════════════════════
//  TEMPLATES DE EMAIL — DENUNCIADO
// ══════════════════════════════════════════════════════════════════════════════

function emailAdvertenciaReportado(opts: {
  nome: string; artigo: string; motivo: string;
  protocolo: string; agora: number; denunciaMotivo: string;
}): string {
  const corpo = `
    <div class="card-accent">
      <div class="aviso"><p>⚠️ &nbsp;<strong>Sua conta recebeu uma Advertência Formal</strong> registrada pela equipe do Tabu.</p></div>
      <p class="val" style="margin-bottom:16px;">Olá, <strong>${opts.nome}</strong>.</p>
      <p class="val">Esta notificação é oficial e permanece registrada no seu histórico de conduta na plataforma.</p>
    </div>
    <div class="card">
      <span class="lbl">ARTIGO VIOLADO</span>
      <div class="chip">${opts.artigo}</div>
      <div class="sep"></div>
      <span class="lbl">MOTIVO DA DENÚNCIA ORIGINAL</span>
      <p class="val" style="margin-bottom:16px;">${opts.denunciaMotivo}</p>
      <span class="lbl">POSIÇÃO OFICIAL DO TABU</span>
      <div class="motivo-box"><p>${opts.motivo}</p></div>
    </div>
    <div class="conseq">
      <span class="lbl" style="margin-bottom:10px;">O QUE ACONTECE AGORA</span>
      <ul>
        <li>Esta advertência fica registrada permanentemente no seu histórico.</li>
        <li>Seu acesso à plataforma não foi bloqueado neste momento.</li>
        <li>Reincidências resultarão em penalidades progressivas.</li>
        <li>Em caso de nova violação, a punição pode ser suspensão ou banimento permanente.</li>
      </ul>
    </div>
    <p class="val" style="color:rgba(255,255,255,0.35); font-size:11px; line-height:1.7; margin-top:16px;">
      Caso acredite que esta advertência foi aplicada de forma incorreta, entre em contato 
      com nossa equipe informando o protocolo acima.
    </p>`;
  return baseTemplate({
    accentColor: "#D4AF37",
    badgeLabel:  "PENALIDADE · ADVERTÊNCIA",
    titulo:      "ADVERTÊNCIA FORMAL",
    subtitulo:   "NOTIFICAÇÃO OFICIAL DE CONDUTA · TABU",
    corpo, protocolo: opts.protocolo, agora: opts.agora,
  });
}

function emailSuspensaoReportado(opts: {
  nome: string; artigo: string; motivo: string; protocolo: string;
  inicioMs: number; fimMs: number; agora: number; denunciaMotivo: string;
}): string {
  const corpo = `
    <div class="card-accent">
      <div class="aviso"><p>🚫 &nbsp;<strong>Sua conta foi suspensa temporariamente</strong> por decisão da equipe do Tabu.</p></div>
      <p class="val" style="margin-bottom:16px;">Olá, <strong>${opts.nome}</strong>.</p>
      <p class="val">Após análise da denúncia registrada contra sua conta, a equipe do Tabu determinou a aplicação de suspensão temporária conforme os Termos de Uso da plataforma.</p>
    </div>
    <div class="card">
      <span class="lbl">PERÍODO DE SUSPENSÃO</span>
      <div class="periodo">
        <div class="periodo-bloco">
          <div class="periodo-lbl">INÍCIO</div>
          <div class="periodo-val">${formatarDataCurta(opts.inicioMs)}</div>
        </div>
        <div class="periodo-bloco">
          <div class="periodo-lbl">TÉRMINO</div>
          <div class="periodo-val">${formatarDataCurta(opts.fimMs)}</div>
        </div>
      </div>
      <div class="sep"></div>
      <span class="lbl">ARTIGO VIOLADO</span>
      <div class="chip">${opts.artigo}</div>
      <div class="sep"></div>
      <span class="lbl">MOTIVO DA DENÚNCIA ORIGINAL</span>
      <p class="val" style="margin-bottom:16px;">${opts.denunciaMotivo}</p>
      <span class="lbl">POSIÇÃO OFICIAL DO TABU</span>
      <div class="motivo-box"><p>${opts.motivo}</p></div>
    </div>
    <div class="conseq">
      <span class="lbl" style="margin-bottom:10px;">O QUE ISSO SIGNIFICA</span>
      <ul>
        <li>Seu acesso ao Tabu está bloqueado durante o período indicado acima.</li>
        <li>Ao término, o acesso será restaurado automaticamente — nenhuma ação é necessária.</li>
        <li>Tentativas de criar novas contas para burlar a suspensão são vedadas pelos Termos de Uso.</li>
        <li>Esta suspensão fica registrada no seu histórico de conduta.</li>
        <li>Nova violação após o retorno pode resultar em banimento permanente.</li>
      </ul>
    </div>
    <p class="val" style="color:rgba(255,255,255,0.35); font-size:11px; line-height:1.7; margin-top:16px;">
      Para solicitar revisão antecipada desta decisão, entre em contato com nossa equipe 
      informando o número de protocolo abaixo.
    </p>`;
  return baseTemplate({
    accentColor: "#FF8C00",
    badgeLabel:  "PENALIDADE · SUSPENSÃO",
    titulo:      "CONTA SUSPENSA",
    subtitulo:   "ACESSO TEMPORARIAMENTE BLOQUEADO · TABU",
    corpo, protocolo: opts.protocolo, agora: opts.agora,
  });
}

function emailBanimentoReportado(opts: {
  nome: string; artigo: string; motivo: string;
  protocolo: string; agora: number; denunciaMotivo: string;
}): string {
  const corpo = `
    <div class="card-accent">
      <div class="aviso"><p>⛔ &nbsp;<strong>Sua conta foi permanentemente banida</strong> da plataforma Tabu.</p></div>
      <p class="val" style="margin-bottom:16px;">Olá, <strong>${opts.nome}</strong>.</p>
      <p class="val">Após análise detalhada pela equipe do Tabu, foi determinado o banimento permanente da sua conta em razão de violação grave dos Termos de Uso da plataforma.</p>
    </div>
    <div class="card">
      <span class="lbl">ARTIGO VIOLADO</span>
      <div class="chip">${opts.artigo}</div>
      <div class="sep"></div>
      <span class="lbl">MOTIVO DA DENÚNCIA ORIGINAL</span>
      <p class="val" style="margin-bottom:16px;">${opts.denunciaMotivo}</p>
      <span class="lbl">POSIÇÃO OFICIAL DO TABU</span>
      <div class="motivo-box"><p>${opts.motivo}</p></div>
    </div>
    <div class="conseq">
      <span class="lbl" style="margin-bottom:10px;">O QUE ISSO SIGNIFICA</span>
      <ul>
        <li>Seu acesso ao Tabu foi revogado de forma permanente e definitiva.</li>
        <li>Sua conta e todos os dados associados poderão ser removidos conforme nossa Política de Privacidade.</li>
        <li>Tentativas de criar novas contas são vedadas e sujeitas a medidas legais (Art. 20º – TU).</li>
        <li>O Tabu reserva-se o direito de acionar as autoridades competentes quando necessário.</li>
      </ul>
    </div>
    <div class="card" style="border-color: rgba(255,255,255,0.06);">
      <span class="lbl">CONTESTAÇÃO FORMAL</span>
      <p class="val" style="margin-bottom:12px;">
        Se acredita que esta decisão foi tomada de forma incorreta, você pode contestá-la 
        formalmente por e-mail. Inclua obrigatoriamente o número de protocolo no assunto da mensagem.
      </p>
      <div class="info-row">
        <span class="info-label">E-MAIL</span>
        <span class="info-value" style="color: #E85D5D;">tabuadministrative@gmail.com</span>
      </div>
      <div class="info-row">
        <span class="info-label">ASSUNTO</span>
        <span class="info-value">Contestação — ${opts.protocolo}</span>
      </div>
    </div>`;
  return baseTemplate({
    accentColor: "#E85D5D",
    badgeLabel:  "PENALIDADE · BANIMENTO",
    titulo:      "CONTA BANIDA",
    subtitulo:   "ACESSO PERMANENTEMENTE REVOGADO · TABU",
    corpo, protocolo: opts.protocolo, agora: opts.agora,
  });
}

function emailConteudoRemovidoReportado(opts: {
  nome: string; artigo: string; motivo: string; protocolo: string;
  conteudoTipo: string; agora: number; denunciaMotivo: string;
}): string {
  const tipoLabel =
    opts.conteudoTipo === "posts"   ? "publicação" :
    opts.conteudoTipo === "stories" ? "story"      :
    opts.conteudoTipo === "chats"   ? "mensagem"   : "conteúdo";

  const corpo = `
    <div class="card-accent">
      <div class="aviso"><p>🗑️ &nbsp;<strong>Um ${tipoLabel} seu foi removido</strong> da plataforma Tabu.</p></div>
      <p class="val" style="margin-bottom:16px;">Olá, <strong>${opts.nome}</strong>.</p>
      <p class="val">Após análise de uma denúncia registrada, a equipe do Tabu determinou a remoção do conteúdo abaixo conforme os Termos de Uso.</p>
    </div>
    <div class="card">
      <div class="info-row">
        <span class="info-label">TIPO</span>
        <span class="info-value">${tipoLabel.toUpperCase()}</span>
      </div>
      <div class="info-row">
        <span class="info-label">ARTIGO</span>
        <span class="info-value"><span class="chip">${opts.artigo}</span></span>
      </div>
      <div class="sep"></div>
      <span class="lbl">MOTIVO DA DENÚNCIA ORIGINAL</span>
      <p class="val" style="margin-bottom:16px;">${opts.denunciaMotivo}</p>
      <span class="lbl">POSIÇÃO OFICIAL DO TABU</span>
      <div class="motivo-box"><p>${opts.motivo}</p></div>
    </div>
    <div class="conseq">
      <span class="lbl" style="margin-bottom:10px;">O QUE ISSO SIGNIFICA</span>
      <ul>
        <li>O conteúdo foi removido permanentemente e não está mais acessível a nenhum usuário.</li>
        <li>Seu acesso à plataforma foi mantido neste momento.</li>
        <li>Esta remoção fica registrada no seu histórico de conduta.</li>
        <li>Reincidências podem resultar em advertência formal, suspensão ou banimento.</li>
        <li>Publicar conteúdo semelhante novamente poderá gerar penalidades mais severas.</li>
      </ul>
    </div>
    <p class="val" style="color:rgba(255,255,255,0.35); font-size:11px; line-height:1.7; margin-top:16px;">
      Caso acredite que a remoção foi indevida, entre em contato com nossa equipe 
      informando o número de protocolo abaixo.
    </p>`;
  return baseTemplate({
    accentColor: "#E85D5D",
    badgeLabel:  "CONTEÚDO · REMOVIDO",
    titulo:      "CONTEÚDO REMOVIDO",
    subtitulo:   "NOTIFICAÇÃO OFICIAL DE REMOÇÃO · TABU",
    corpo, protocolo: opts.protocolo, agora: opts.agora,
  });
}

// ══════════════════════════════════════════════════════════════════════════════
//  TEMPLATES DE EMAIL — DENUNCIANTE
// ══════════════════════════════════════════════════════════════════════════════

function emailDenunciaIgnorada(opts: {
  nome: string; denunciaMotivo: string; protocolo: string; agora: number;
}): string {
  const corpo = `
    <div class="card">
      <p class="val" style="margin-bottom:16px;">Olá, <strong>${opts.nome}</strong>.</p>
      <p class="val">Sua denúncia foi recebida e analisada cuidadosamente pela equipe do Tabu.</p>
      <div class="sep"></div>
      <span class="lbl">RESULTADO DA ANÁLISE</span>
      <div class="sucesso">
        <p>Após revisão detalhada, a equipe não identificou violações suficientes que justifiquem medidas disciplinares neste momento.</p>
      </div>
      <div class="info-row" style="margin-top:16px;">
        <span class="info-label">MOTIVO</span>
        <span class="info-value">${opts.denunciaMotivo}</span>
      </div>
    </div>
    <div class="conseq">
      <span class="lbl" style="margin-bottom:10px;">PRÓXIMOS PASSOS</span>
      <ul>
        <li>Esta denúncia foi arquivada como improcedente no sistema.</li>
        <li>O caso poderá ser reaberto mediante novas evidências.</li>
        <li>Continue reportando comportamentos inadequados — cada denúncia contribui para a segurança da comunidade.</li>
        <li>Em caso de urgência, entre em contato diretamente com nossa equipe.</li>
      </ul>
    </div>
    <p class="val" style="color:rgba(255,255,255,0.4); font-size:11px; line-height:1.7; margin-top:16px;">
      Agradecemos sua contribuição para tornar o Tabu um ambiente mais seguro e respeitoso.
    </p>`;
  return baseTemplate({
    accentColor: "#8B6914",
    badgeLabel:  "DENÚNCIA · ANALISADA",
    titulo:      "DENÚNCIA REVISADA",
    subtitulo:   "RESULTADO DA ANÁLISE · TABU",
    corpo, protocolo: opts.protocolo, agora: opts.agora,
  });
}

function emailDenunciaResolvida(opts: {
  nome: string; acaoLabel: string; denunciaMotivo: string;
  artigo: string; protocolo: string; agora: number;
}): string {
  const corpo = `
    <div class="card">
      <p class="val" style="margin-bottom:16px;">Olá, <strong>${opts.nome}</strong>.</p>
      <p class="val">Sua denúncia foi revisada e <strong>medidas foram tomadas</strong> pela equipe do Tabu.</p>
      <div class="sep"></div>
      <div class="sucesso">
        <p>✅ &nbsp;<strong>Ação aplicada: ${opts.acaoLabel}</strong><br/>
        A situação foi tratada de acordo com os Termos de Uso da plataforma.</p>
      </div>
      <div class="info-row" style="margin-top:16px;">
        <span class="info-label">MOTIVO</span>
        <span class="info-value">${opts.denunciaMotivo}</span>
      </div>
      <div class="info-row">
        <span class="info-label">ARTIGO</span>
        <span class="info-value">${opts.artigo}</span>
      </div>
    </div>
    <div class="card" style="border-color:rgba(255,255,255,0.06);">
      <p class="val" style="font-size:11px; color:rgba(255,255,255,0.4); line-height:1.7;">
        Por respeito à privacidade de todos os envolvidos, os detalhes específicos 
        da penalidade aplicada não são divulgados ao denunciante. Sua contribuição 
        foi fundamental para manter a comunidade segura.
      </p>
    </div>
    <p class="val" style="color:rgba(255,255,255,0.4); font-size:11px; line-height:1.7; margin-top:16px;">
      Agradecemos por ajudar a tornar o Tabu um ambiente mais seguro e respeitoso para todos.
    </p>`;
  return baseTemplate({
    accentColor: "#4CAF50",
    badgeLabel:  "DENÚNCIA · RESOLVIDA",
    titulo:      "MEDIDA APLICADA",
    subtitulo:   "SUA DENÚNCIA GEROU RESULTADO · TABU",
    corpo, protocolo: opts.protocolo, agora: opts.agora,
  });
}

// ══════════════════════════════════════════════════════════════════════════════
//  TEMPLATES DE EMAIL — CONVITES
// ══════════════════════════════════════════════════════════════════════════════

function emailConviteAprovado(opts: {
  nome: string; codigo: string; protocolo: string; agora: number;
}): string {
  const corpo = `
    <div class="card-accent">
      <div class="sucesso"><p>✅ &nbsp;<strong>Sua solicitação de acesso foi aprovada.</strong></p></div>
      <p class="val" style="margin-bottom:16px;">Prezado(a) <strong>${opts.nome}</strong>,</p>
      <p class="val">
        Após análise da sua solicitação, a equipe administrativa do Tabu tem o prazer 
        de informar que seu acesso à plataforma foi <strong>aprovado</strong>.
      </p>
    </div>
    <div class="card">
      <span class="lbl">SEU CÓDIGO DE CONVITE</span>
      <div style="background:rgba(255,45,122,0.08);border:1px solid rgba(255,45,122,0.45);
                  padding:28px;text-align:center;margin:14px 0 10px;">
        <div style="font-family:'Syne',sans-serif;font-size:30px;font-weight:800;
                    letter-spacing:8px;color:#FF2D7A;">${opts.codigo}</div>
      </div>
      <p class="val" style="font-size:11px;color:rgba(255,255,255,0.4);line-height:1.7;">
        Este código é <strong>pessoal e intransferível</strong>. 
        Não o compartilhe com terceiros. O Tabu nunca solicitará seu código por outros meios.
      </p>
    </div>
    <div class="conseq">
      <span class="lbl" style="margin-bottom:10px;">COMO UTILIZAR</span>
      <ul>
        <li>Abra o aplicativo Tabu e selecione <strong>Criar conta</strong>.</li>
        <li>Quando solicitado, insira o código de convite acima.</li>
        <li>Complete o cadastro com as informações requeridas.</li>
        <li>Ao criar sua conta, você concorda com os Termos de Uso e a Política de Privacidade do Tabu.</li>
      </ul>
    </div>
    <p class="val" style="color:rgba(255,255,255,0.3);font-size:11px;line-height:1.7;margin-top:16px;">
      Seja bem-vindo(a) à plataforma. Esperamos que aproveite a experiência.
    </p>`;
  return baseTemplate({
    accentColor: "#FF2D7A",
    badgeLabel:  "ACESSO · APROVADO",
    titulo:      "BEM-VINDO AO TABU",
    subtitulo:   "SUA SOLICITAÇÃO FOI APROVADA · ACESSO LIBERADO",
    corpo, protocolo: opts.protocolo, agora: opts.agora,
  });
}

function emailConviteRecusado(opts: {
  nome: string; motivo: string; protocolo: string; agora: number;
}): string {
  const motivoFinal = opts.motivo.trim() ||
    "Sua solicitação não atendeu aos critérios necessários para acesso à plataforma neste momento.";
  const corpo = `
    <div class="card-accent">
      <div class="aviso"><p>⚠️ &nbsp;<strong>Sua solicitação de acesso não foi aprovada.</strong></p></div>
      <p class="val" style="margin-bottom:16px;">Prezado(a) <strong>${opts.nome}</strong>,</p>
      <p class="val">
        Agradecemos seu interesse na plataforma Tabu. Após análise detalhada da sua 
        solicitação pela equipe administrativa, informamos que, no momento, não é 
        possível conceder o acesso requerido.
      </p>
    </div>
    <div class="card">
      <span class="lbl">FUNDAMENTAÇÃO DA DECISÃO</span>
      <div class="motivo-box"><p>${motivoFinal}</p></div>
    </div>
    <div class="conseq">
      <span class="lbl" style="margin-bottom:10px;">INFORMAÇÕES ADICIONAIS</span>
      <ul>
        <li>Esta decisão foi tomada com base nas políticas internas de acesso da plataforma.</li>
        <li>O Tabu reserva-se o direito de recusar acessos sem necessidade de justificativa adicional.</li>
        <li>Não é possível fornecer detalhes suplementares sobre os critérios de avaliação.</li>
        <li>Em caso de questionamento formal, entre em contato pelo e-mail abaixo, informando o protocolo.</li>
      </ul>
    </div>
    <p class="val" style="color:rgba(255,255,255,0.3);font-size:11px;line-height:1.7;margin-top:16px;">
      Agradecemos a compreensão. Atenciosamente, Equipe Tabu.
    </p>`;
  return baseTemplate({
    accentColor: "#E85D5D",
    badgeLabel:  "ACESSO · RECUSADO",
    titulo:      "SOLICITAÇÃO RECUSADA",
    subtitulo:   "SEU PEDIDO DE ACESSO NÃO FOI APROVADO · TABU",
    corpo, protocolo: opts.protocolo, agora: opts.agora,
  });
}

// ══════════════════════════════════════════════════════════════════════════════
//  HELPERS — DATABASE
// ══════════════════════════════════════════════════════════════════════════════
function gerarProtocolo(): string {
  const ts   = Date.now().toString(36).toUpperCase();
  const rand = Math.random().toString(36).substring(2, 6).toUpperCase();
  return `TABU-${ts}-${rand}`;
}

async function getEmail(uid: string): Promise<string | null> {
  try {
    const snap = await getDatabase().ref(`Users/${uid}/email`).get();
    return snap.val() ?? null;
  } catch { return null; }
}

async function getNome(uid: string): Promise<string> {
  try {
    const snap = await getDatabase().ref(`Users/${uid}/name`).get();
    return snap.val() ?? uid;
  } catch { return uid; }
}

// ══════════════════════════════════════════════════════════════════════════════
//  HELPERS — VERIFICAÇÃO LAZY DE SUSPENSÃO
//  Agora verifica a suspensão apenas quando chamada, não constantemente
// ══════════════════════════════════════════════════════════════════════════════
async function verificarSuspensaoUsuario(uid: string): Promise<void> {
  const db    = getDatabase();
  const agora = Date.now();
  
  const userSnap = await db.ref(`Users/${uid}`).get();
  if (!userSnap.exists()) return;
  
  const user = userSnap.val() as UserSuspenso;
  
  if (user.suspenso && user.suspensao_fim && user.suspensao_fim <= agora) {
    await db.ref(`Users/${uid}`).update({
      suspenso:                 null,
      suspensao_fim:            null,
      penalidade_ativa:         null,
      reativacao_solicitada:    null,
      reativacao_solicitada_em: null,
    });
    console.log(`[verificarSuspensaoUsuario] Suspensão expirada para uid=${uid}`);
  }
}

// ══════════════════════════════════════════════════════════════════════════════
//  HELPERS — NOTIFICAÇÕES
// ══════════════════════════════════════════════════════════════════════════════

/** Chave de data UTC no formato "yyyy-mm-dd" */
function getTodayKey(): string {
  const d  = new Date();
  const mm = String(d.getUTCMonth() + 1).padStart(2, "0");
  const dd = String(d.getUTCDate()).padStart(2, "0");
  return `${d.getUTCFullYear()}-${mm}-${dd}`;
}

/** Verifica limites diários antes de enviar uma notificação */
async function canSendNotification(
  uid:  string,
  type: "follow" | "like" | "comment",
): Promise<boolean> {
  const db    = getDatabase();
  const today = getTodayKey();
  const snap  = await db.ref(`NotificationsDailyCount/${uid}/${today}`).get();
  if (!snap.exists()) return true;

  const data  = snap.val() as Record<string, number>;
  if ((data.total ?? 0) >= MAX_DAILY) return false;

  const byType = data[type] ?? 0;
  if (type === "follow"  && byType >= MAX_FOLLOW_PER_DAY)  return false;
  if (type === "like"    && byType >= MAX_LIKE_PER_DAY)    return false;
  if (type === "comment" && byType >= MAX_COMMENT_PER_DAY) return false;
  return true;
}

/** Incrementa os contadores diários usando ServerValue.increment */
async function incrementDailyCount(uid: string, type: string): Promise<void> {
  const db  = getDatabase();
  const ref = db.ref(`NotificationsDailyCount/${uid}/${getTodayKey()}`);
  await Promise.all([
    ref.child("total").set(ServerValue.increment(1)),
    ref.child(type).set(ServerValue.increment(1)),
    ref.child("updated_at").set(Date.now()),
  ]);
}

/** Recalcula o badge de notificações não lidas */
async function updateNotifBadge(uid: string): Promise<void> {
  const db   = getDatabase();
  const snap = await db.ref(`Notifications/${uid}`).get();
  if (!snap.exists()) {
    await db.ref(`Users/${uid}/unreadNotificationsCount`).set(0);
    return;
  }
  let count = 0;
  snap.forEach((child) => {
    const val = child.val() as Record<string, unknown>;
    if (!val?.read) count++;
  });
  await db.ref(`Users/${uid}/unreadNotificationsCount`).set(count);
}

// functions/src/index.ts - FUNÇÃO deleteAccount SIMPLIFICADA

export const deleteAccount = onCall(
  { region: "us-central1" },
  async (request) => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Não autenticado.");
    }
 
    const uid = request.auth.uid;
    const db  = getDatabase();
 
    console.log(`[deleteAccount] Iniciando deleção para uid=${uid}`);
 
    try {
      // ══════════════════════════════════════════════════════════════════════
      //  DELEÇÃO SIMPLIFICADA — Remove apenas dados diretos do usuário
      // ══════════════════════════════════════════════════════════════════════
      
      // ── 1. Remove nós diretos do usuário ─────────────────────────────────
      await db.ref().update({
        [`Users/${uid}`]:                   null,
        [`Posts/${uid}`]:                   null,  // Remove todos os posts do usuário
        [`Gallery/${uid}`]:                 null,
        [`Notifications/${uid}`]:           null,
        [`NotificationsDailyCount/${uid}`]: null,
        [`UserChats/${uid}`]:               null,
        [`Followers/${uid}`]:               null,  // Remove lista de seguidores
        [`InviteRequests/${uid}`]:          null,
        [`InviteRequestsArquivo/${uid}`]:   null,
        [`UserChatRequests/${uid}`]:        null,
      });
 
      console.log(`[deleteAccount] Dados principais removidos para uid=${uid}`);
 
      // ── 2. Firebase Storage ──────────────────────────────────────────────
      await Promise.allSettled([
        deleteStorageFolder(`avatars/${uid}`),
        deleteStorageFolder(`posts/${uid}`),
        deleteStorageFolder(`gallery/${uid}`),
        deleteStorageFolder(`festas/${uid}`),
      ]);
 
      console.log(`[deleteAccount] Storage limpo para uid=${uid}`);
 
      // ── 3. Firebase Auth ─────────────────────────────────────────────────
      await getAuth().deleteUser(uid);
 
      console.log(`[deleteAccount] Conta uid=${uid} deletada com sucesso.`);
      return { sucesso: true };
      
    } catch (error) {
      console.error(`[deleteAccount] Erro ao deletar uid=${uid}:`, error);
      throw new HttpsError(
        "internal",
        "Erro ao processar exclusão da conta.",
        { originalError: String(error) }
      );
    }
  }
);
 
// ── Helper: deleta pasta no Storage recursivamente ───────────────────────────
async function deleteStorageFolder(path: string): Promise<void> {
  const { getStorage } = await import("firebase-admin/storage");
  try {
    const bucket = getStorage().bucket();
    const [files] = await bucket.getFiles({ prefix: `${path}/` });
    if (files.length === 0) return;
    await Promise.all(files.map((f) => f.delete().catch(() => null)));
    console.log(`[deleteStorageFolder] ${files.length} arquivos removidos em ${path}`);
  } catch (err) {
    console.warn(`[deleteStorageFolder] Falha em ${path}:`, err);
  }
}
 
/** Envia push via FCM — remove token inválido automaticamente */
async function sendFcmNotif(opts: {
  recipientUid: string;
  title:        string;
  body:         string;
  data:         Record<string, string>;
}): Promise<void> {
  const db        = getDatabase();
  const tokenSnap = await db.ref(`Users/${opts.recipientUid}/fcmToken`).get();
  const token     = tokenSnap.val() as string | null;
 
  if (!token) {
    console.warn(`[sendFcmNotif] No FCM token for uid=${opts.recipientUid}`);
    return;
  }
 
  try {
    const result = await getMessaging().send({
      token,
      notification: { title: opts.title, body: opts.body },
      data: opts.data,
      android: { priority: "high", notification: { sound: "default" } },
      apns:    { payload: { aps: { sound: "default", badge: 1 } } },
    });
    console.log(`[sendFcmNotif] Sent to ${opts.recipientUid}: ${result}`);
  } catch (err: unknown) {
    console.error(`[sendFcmNotif] Error sending to ${opts.recipientUid}:`, err);
    const code = (err as { code?: string })?.code;
    if (
      code === "messaging/invalid-registration-token" ||
      code === "messaging/registration-token-not-registered"
    ) {
      console.log(`[sendFcmNotif] Removing invalid token for ${opts.recipientUid}`);
      await db.ref(`Users/${opts.recipientUid}/fcmToken`).remove();
    }
  }
}

/** Grava notificação no RTDB + atualiza badge + envia FCM */
async function writeAndNotify(uid: string, notif: NotifData, fcmBody: string): Promise<void> {
  const db  = getDatabase();
  const key = db.ref(`Notifications/${uid}`).push().key!;
  await db.ref(`Notifications/${uid}/${key}`).set({ ...notif, id: key });
  await updateNotifBadge(uid);
  await sendFcmNotif({
    recipientUid: uid,
    title:        notif.title,
    body:         fcmBody,
    data: {
      type:       notif.type,
      targetId:   notif.target_id   ?? "",
      targetType: notif.target_type ?? "",
      actorUid:   notif.actor_uid   ?? "",
    },
  });
}

// ══════════════════════════════════════════════════════════════════════════════
//  HELPER — ENVIO DE FCM PARA CHAT (reutilizado em notificarNovaMensagem)
// ══════════════════════════════════════════════════════════════════════════════
async function sendChatFcm(opts: {
  token:       string;
  recipientId: string;
  chatId:      string;
  senderId:    string;
  msgId:       string;
  senderName:  string;
  body:        string;
}): Promise<void> {
  const db = getDatabase();
  try {
    await getMessaging().send({
      token: opts.token,
      notification: { title: opts.senderName, body: opts.body },
      data: {
        type:       "chat_message",
        chat_id:    opts.chatId,
        other_uid:  opts.senderId,
        message_id: opts.msgId,
      },
      android: { priority: "high", notification: { sound: "default" } },
      apns: {
        payload: {
          aps: { sound: "default", badge: 1, "thread-id": opts.chatId },
        },
      },
    });
    console.log(`[sendChatFcm] Sent to ${opts.recipientId}`);
  } catch (err: unknown) {
    console.error(`[sendChatFcm] Error:`, err);
    const code = (err as { code?: string })?.code;
    if (
      code === "messaging/invalid-registration-token" ||
      code === "messaging/registration-token-not-registered"
    ) {
      await db.ref(`Users/${opts.recipientId}/fcmToken`).remove();
    }
  }
}

// ══════════════════════════════════════════════════════════════════════════════
//  1. PROCESSAR DENÚNCIA
// ══════════════════════════════════════════════════════════════════════════════
export const processarDenuncia = onCall<ProcessarDenunciaData>(
  { region: "us-central1" },
  async (request) => {
    const db = getDatabase();

    if (!request.auth) throw new HttpsError("unauthenticated", "Não autenticado.");
    const adminSnap = await db.ref(`Administratives/${request.auth.uid}`).get();
    if (!adminSnap.val()) throw new HttpsError("permission-denied", "Acesso negado.");

    const { denunciaId, denunciaTipo, acao, motivoAdmin, artigoViolado,
            suspensaoInicio, suspensaoFim } = request.data;

    if (!denunciaId || !denunciaTipo || !acao)
      throw new HttpsError("invalid-argument", "Dados insuficientes.");

    const denunciaRef  = db.ref(`Reports/${denunciaTipo}/${denunciaId}`);
    const denunciaSnap = await denunciaRef.get();
    if (!denunciaSnap.exists()) throw new HttpsError("not-found", "Denúncia não encontrada.");

    const denuncia  = denunciaSnap.val() as Denuncia;
    const protocolo = gerarProtocolo();
    const agora     = Date.now();

    const reporterUid: string | null =
      denuncia.reporter_uid ?? denuncia.reporter_id ?? null;
    const reportedUid: string | null =
      denuncia.post_owner_id  ?? denuncia.story_owner_id ??
      denuncia.reported_uid   ?? denuncia.reported_user_id ?? null;
    const conteudoId: string | null =
      denuncia.post_id ?? denuncia.story_id ?? denuncia.chat_id ?? null;

    const [reporterEmail, reportedEmail, reporterNome, reportedNome] =
      await Promise.all([
        reporterUid ? getEmail(reporterUid) : null,
        reportedUid ? getEmail(reportedUid) : null,
        reporterUid ? getNome(reporterUid)  : "Usuário",
        reportedUid ? getNome(reportedUid)  : "Usuário",
      ]);

    const descricaoInfracao = motivoAdmin?.trim() ?? "";
    const artigoFinal       = artigoViolado ?? denuncia.artigo ?? "—";
    const denunciaMotivo    = denuncia.motivo_label ?? denuncia.motivo ?? "—";

    const penalidade: Penalidade = {
      protocolo,
      acao,
      motivo:         denunciaMotivo,
      motivo_admin:   descricaoInfracao,
      artigo_violado: artigoFinal,
      aplicada_em:    agora,
      aplicada_por:   request.auth.uid,
      denuncia_id:    denunciaId,
      denuncia_tipo:  denunciaTipo,
      vista:          false,
    };

    const updates: Record<string, unknown> = {};

    // ── IGNORAR ────────────────────────────────────────────────────────────
    if (acao === "ignorar") {
      updates[`Reports/${denunciaTipo}/${denunciaId}/status`]       = "dismissed";
      updates[`Reports/${denunciaTipo}/${denunciaId}/resolvido_em`] = agora;
      updates[`Reports/${denunciaTipo}/${denunciaId}/protocolo`]    = protocolo;
      updates[`Reports/${denunciaTipo}/${denunciaId}/admin_uid`]    = request.auth.uid;
    }

    // ── ADVERTÊNCIA ────────────────────────────────────────────────────────
    if (acao === "advertencia" && reportedUid) {
      const penRef = db.ref(`Users/${reportedUid}/penalidades`).push();
      updates[`Users/${reportedUid}/penalidades/${penRef.key}`]     = { ...penalidade, tipo: "advertencia" };
      updates[`Users/${reportedUid}/penalidade_ativa`]              = "advertencia";
      updates[`Users/${reportedUid}/report_count`]                  = ServerValue.increment(1);
      updates[`Reports/${denunciaTipo}/${denunciaId}/status`]       = "actioned";
      updates[`Reports/${denunciaTipo}/${denunciaId}/acao_tomada`]  = "advertencia";
      updates[`Reports/${denunciaTipo}/${denunciaId}/resolvido_em`] = agora;
      updates[`Reports/${denunciaTipo}/${denunciaId}/protocolo`]    = protocolo;
    }

    // ── SUSPENSÃO ──────────────────────────────────────────────────────────
    if (acao === "suspensao" && reportedUid) {
      const inicio = suspensaoInicio ?? agora;
      const fim    = suspensaoFim    ?? agora + 7 * 24 * 60 * 60 * 1000;
      const penRef = db.ref(`Users/${reportedUid}/penalidades`).push();
      updates[`Users/${reportedUid}/penalidades/${penRef.key}`]     = {
        ...penalidade, tipo: "suspensao",
        suspensao_inicio: inicio, suspensao_fim: fim, vista: true,
      };
      updates[`Users/${reportedUid}/suspenso`]                      = true;
      updates[`Users/${reportedUid}/suspensao_fim`]                 = fim;
      updates[`Users/${reportedUid}/penalidade_ativa`]              = "suspensao";
      updates[`Users/${reportedUid}/report_count`]                  = ServerValue.increment(1);
      updates[`Reports/${denunciaTipo}/${denunciaId}/status`]       = "actioned";
      updates[`Reports/${denunciaTipo}/${denunciaId}/acao_tomada`]  = "suspensao";
      updates[`Reports/${denunciaTipo}/${denunciaId}/resolvido_em`] = agora;
      updates[`Reports/${denunciaTipo}/${denunciaId}/protocolo`]    = protocolo;
    }

    // ── BANIMENTO ──────────────────────────────────────────────────────────
    if (acao === "banimento" && reportedUid) {
      const penRef = db.ref(`Users/${reportedUid}/penalidades`).push();
      updates[`Users/${reportedUid}/penalidades/${penRef.key}`]     = { ...penalidade, tipo: "banimento", vista: true };
      updates[`Users/${reportedUid}/banido`]                        = true;
      updates[`Users/${reportedUid}/banido_em`]                     = agora;
      updates[`Users/${reportedUid}/penalidade_ativa`]              = "banimento";
      updates[`Reports/${denunciaTipo}/${denunciaId}/status`]       = "actioned";
      updates[`Reports/${denunciaTipo}/${denunciaId}/acao_tomada`]  = "banimento";
      updates[`Reports/${denunciaTipo}/${denunciaId}/resolvido_em`] = agora;
      updates[`Reports/${denunciaTipo}/${denunciaId}/protocolo`]    = protocolo;
      try { await getAuth().updateUser(reportedUid, { disabled: true }); } catch { /* ignore */ }
    }

    // ── REMOÇÃO DE CONTEÚDO ────────────────────────────────────────────────
    if (acao === "remover_conteudo" && conteudoId) {
      let contentPath: string | null = null;
      if (denunciaTipo === "posts")   contentPath = `Posts/post/${conteudoId}`;
      if (denunciaTipo === "stories") contentPath = `Posts/story/${conteudoId}`;
      if (denunciaTipo === "chats")   contentPath = `Chats/${conteudoId}`;
      if (contentPath) updates[contentPath] = null;

      updates[`Reports/${denunciaTipo}/${denunciaId}/status`]       = "actioned";
      updates[`Reports/${denunciaTipo}/${denunciaId}/acao_tomada`]  = "remover_conteudo";
      updates[`Reports/${denunciaTipo}/${denunciaId}/resolvido_em`] = agora;
      updates[`Reports/${denunciaTipo}/${denunciaId}/protocolo`]    = protocolo;

      if (reportedUid) {
        const penRef = db.ref(`Users/${reportedUid}/penalidades`).push();
        updates[`Users/${reportedUid}/penalidades/${penRef.key}`] = {
          ...penalidade, tipo: "remover_conteudo",
          conteudo_removido: conteudoId, conteudo_tipo: denunciaTipo, vista: false,
        };
      }
    }

    await db.ref().update(updates);

    // Arquivar
    const arquivoSnap = await denunciaRef.get();
    if (arquivoSnap.exists()) {
      await db.ref(`Arquivo/${protocolo}`).set({
        ...arquivoSnap.val(), protocolo, arquivado_em: agora, acao_final: acao,
      });
    }

    // ── Envio de e-mails ───────────────────────────────────────────────────
    const emailUser   = process.env.EMAIL_USER ?? "";
    const transporter = getTransporter();
    const acaoLabels: Record<string, string> = {
      advertencia:      "ADVERTÊNCIA FORMAL",
      suspensao:        "SUSPENSÃO TEMPORÁRIA",
      banimento:        "BANIMENTO PERMANENTE",
      remover_conteudo: "REMOÇÃO DE CONTEÚDO",
      ignorar:          "ARQUIVADO SEM MEDIDAS",
    };
    const acaoLabelStr = acaoLabels[acao] ?? acao.toUpperCase();

    if (acao === "ignorar" && reporterEmail) {
      await transporter.sendMail({
        from:    `"Tabu · Suporte" <${emailUser}>`,
        to:      reporterEmail,
        subject: `[${protocolo}] Sua denúncia foi analisada — Tabu`,
        html:    emailDenunciaIgnorada({ nome: reporterNome, denunciaMotivo, protocolo, agora }),
      });
      return { sucesso: true, protocolo };
    }

    if (reportedEmail) {
      let htmlReportado = "";
      if (acao === "advertencia") {
        htmlReportado = emailAdvertenciaReportado({
          nome: reportedNome, artigo: artigoFinal, motivo: descricaoInfracao,
          protocolo, agora, denunciaMotivo,
        });
      } else if (acao === "suspensao") {
        htmlReportado = emailSuspensaoReportado({
          nome: reportedNome, artigo: artigoFinal, motivo: descricaoInfracao,
          protocolo, agora, denunciaMotivo,
          inicioMs: suspensaoInicio ?? agora,
          fimMs:    suspensaoFim    ?? agora + 7 * 24 * 60 * 60 * 1000,
        });
      } else if (acao === "banimento") {
        htmlReportado = emailBanimentoReportado({
          nome: reportedNome, artigo: artigoFinal, motivo: descricaoInfracao,
          protocolo, agora, denunciaMotivo,
        });
      } else if (acao === "remover_conteudo") {
        htmlReportado = emailConteudoRemovidoReportado({
          nome: reportedNome, artigo: artigoFinal, motivo: descricaoInfracao,
          protocolo, agora, denunciaMotivo, conteudoTipo: denunciaTipo,
        });
      }
      if (htmlReportado) {
        await transporter.sendMail({
          from:    `"Tabu · Suporte" <${emailUser}>`,
          to:      reportedEmail,
          subject: `[${protocolo}] Notificação de penalidade: ${acaoLabelStr} — Tabu`,
          html:    htmlReportado,
        });
      }
    }

    if (reporterEmail) {
      await transporter.sendMail({
        from:    `"Tabu · Suporte" <${emailUser}>`,
        to:      reporterEmail,
        subject: `[${protocolo}] Medidas aplicadas à sua denúncia — Tabu`,
        html:    emailDenunciaResolvida({
          nome: reporterNome, acaoLabel: acaoLabelStr,
          denunciaMotivo, artigo: artigoFinal, protocolo, agora,
        }),
      });
    }

    return { sucesso: true, protocolo };
  }
);

// ══════════════════════════════════════════════════════════════════════════════
//  2. TAREFAS DE MANUTENÇÃO CONSOLIDADAS (1x por dia às 3h da manhã)
//  
//  REDUÇÃO DE CUSTO: Consolidamos 3 funções agendadas em 1 única função diária
//  - verificarSuspensoes (removida - agora é lazy)
//  - scheduleArchiveParties (integrada aqui)
//  - limparNotificationLocks (integrada aqui)
// ══════════════════════════════════════════════════════════════════════════════
export const manutencaoDiaria = onSchedule(
  { 
    schedule: "0 3 * * *", 
    timeZone: "America/Sao_Paulo", 
    region: "us-central1",
    // ✅ OTIMIZAÇÃO 1: Limitar recursos
    memory: "256MiB",        // Reduz de 1GB padrão
    timeoutSeconds: 300     // 5min ao invés de 9min padrão
  },
  async () => {
    const db = getDatabase();
    const agora = Date.now();
    
    console.log("[manutencaoDiaria] Iniciando tarefas de manutenção...");
    
    // ✅ OTIMIZAÇÃO 2: Rodar tarefas em paralelo com Promise.allSettled
    const resultados = await Promise.allSettled([
      arquivarFestasVencidas(db, agora),
      limparLocksAntigos(db, agora),
      limparContadoresAntigos(db, agora)
    ]);
    
    // Log dos resultados
    resultados.forEach((resultado, idx) => {
      const tarefa = ["Arquivar festas", "Limpar locks", "Limpar contadores"][idx];
      if (resultado.status === "rejected") {
        console.error(`[manutencaoDiaria] ${tarefa} falhou:`, resultado.reason);
      } else {
        console.log(`[manutencaoDiaria] ${tarefa} concluída`);
      }
    });
    
    console.log("[manutencaoDiaria] Manutenção concluída");
  }
);

// ── FUNÇÕES AUXILIARES (modularizado para facilitar testes) ──────────────

async function arquivarFestasVencidas(db: Database, agora: number): Promise<void> {
  const festasRef = db.ref("Festas");
  
  // ✅ OTIMIZAÇÃO 3: Query mais eficiente
  // Considere criar um índice composto: { "status": true, "data_fim": true }
  const festasSnap = await festasRef
    .orderByChild("data_fim")
    .endAt(agora)           // Pega apenas festas já vencidas
    .limitToFirst(100)
    .get();
  
  if (!festasSnap.exists()) {
    console.log("[arquivarFestas] Nenhuma festa para arquivar");
    return;
  }
  
  const updates: Record<string, string> = {};
  let count = 0;
  
  festasSnap.forEach((child) => {
    const festa = child.val() as Record<string, unknown>;
    const festaId = child.key as string;
    
    // ✅ OTIMIZAÇÃO 4: Só atualiza se status for "ativa"
    if (festa?.status === "ativa") {
      updates[`${festaId}/status`] = "arquivada";
      updates[`${festaId}/arquivada_em`] = agora.toString();
      count++;
    }
  });
  
  if (count > 0) {
    await festasRef.update(updates);
    console.log(`[arquivarFestas] ${count} festas arquivadas`);
  } else {
    console.log("[arquivarFestas] Todas as festas já estavam arquivadas");
  }
}

async function limparLocksAntigos(db: Database, agora: number): Promise<void> {
  const cutoff = agora - 24 * 60 * 60 * 1000;
  const locksRef = db.ref("NotificationLocks/chat_msg");
  
  const locksSnap = await locksRef
    .orderByChild("created_at")
    .endAt(cutoff)
    .limitToFirst(200)
    .get();
  
  if (!locksSnap.exists()) {
    console.log("[limparLocks] Nenhum lock antigo encontrado");
    return;
  }
  
  // ✅ OTIMIZAÇÃO 5: Usar array de keys para delete em batch
  const keysParaRemover: string[] = [];
  locksSnap.forEach((child) => {
    keysParaRemover.push(child.key!);
  });
  
  // Remove em batch (mais eficiente)
  const updates: Record<string, null> = {};
  keysParaRemover.forEach(key => {
    updates[key] = null;
  });
  
  await locksRef.update(updates);
  console.log(`[limparLocks] ${keysParaRemover.length} locks removidos`);
}

async function limparContadoresAntigos(db: Database, agora: number): Promise<void> {
  const sevenDaysAgo = new Date(agora - 7 * 24 * 60 * 60 * 1000);
  const cutoffKey = `${sevenDaysAgo.getUTCFullYear()}-${String(sevenDaysAgo.getUTCMonth() + 1).padStart(2, "0")}-${String(sevenDaysAgo.getUTCDate()).padStart(2, "0")}`;
  
  // ✅ OTIMIZAÇÃO 6: Processar de forma incremental com cursor
  // Armazena último usuário processado para continuar na próxima execução
  const configRef = db.ref("_maintenance/lastProcessedUser");
  const lastProcessed = (await configRef.get()).val() as string | null;
  
  let query = db.ref("NotificationsDailyCount").limitToFirst(50);
  
  if (lastProcessed) {
    query = query.startAfter(lastProcessed);
  }
  
  const countsSnap = await query.get();
  
  if (!countsSnap.exists()) {
    // Reinicia do começo se chegou ao fim
    await configRef.set(null);
    console.log("[limparContadores] Ciclo completo, reiniciando cursor");
    return;
  }
  
  const updates: Record<string, null> = {};
  let lastUid: string | null = null;
  let totalRemovido = 0;
  
  countsSnap.forEach((userChild) => {
    const uid = userChild.key as string;
    lastUid = uid;
    
    userChild.forEach((dateChild) => {
      const dateKey = dateChild.key as string;
      if (dateKey < cutoffKey) {
        updates[`NotificationsDailyCount/${uid}/${dateKey}`] = null;
        totalRemovido++;
      }
    });
  });
  
  if (Object.keys(updates).length > 0) {
    await db.ref().update(updates);
    console.log(`[limparContadores] ${totalRemovido} contadores removidos`);
  }
  
  // Salva último usuário processado
  if (lastUid) {
    await configRef.set(lastUid);
  }
}

// ══════════════════════════════════════════════════════════════════════════════
//  3. BADGE DE CHATS NÃO LIDOS
// ══════════════════════════════════════════════════════════════════════════════
export const updateUnreadChatsCount = onValueWritten(
  { ref: "Chats/{chatId}/unreadCount/{uid}", region: "us-central1" },
  async (event) => {
    const { uid } = event.params;
    const db = getDatabase();
    
    // Verifica suspensão do usuário de forma lazy
    await verificarSuspensaoUsuario(uid);
    
    const userChatsSnap = await db.ref(`UserChats/${uid}`).get();
    if (!userChatsSnap.exists()) {
      await db.ref(`Users/${uid}/unreadChatsCount`).set(0);
      return null;
    }
    const chatIds = Object.keys(userChatsSnap.val() as Record<string, unknown>);
    const snaps   = await Promise.all(chatIds.map((id) => db.ref(`Chats/${id}/unreadCount/${uid}`).get()));
    const count   = snaps.reduce((acc, snap) => {
      const val = snap.val();
      return acc + (typeof val === "number" && val > 0 ? 1 : 0);
    }, 0);
    await db.ref(`Users/${uid}/unreadChatsCount`).set(count);
    return null;
  }
);

// ══════════════════════════════════════════════════════════════════════════════
//  4. PROCESSAR PEDIDO DE CONVITE
// ══════════════════════════════════════════════════════════════════════════════
type AcaoPedidoConvite = "aprovar" | "rejeitar";

interface ProcessarPedidoConviteData {
  pedidoId:        string;
  acao:            AcaoPedidoConvite;
  motivoRejeicao?: string;
}

export const processarPedidoConvite = onCall<ProcessarPedidoConviteData>(
  { region: "us-central1" },
  async (request) => {
    const db = getDatabase();

    if (!request.auth) throw new HttpsError("unauthenticated", "Não autenticado.");
    const adminSnap = await db.ref(`Administratives/${request.auth.uid}`).get();
    if (!adminSnap.val()) throw new HttpsError("permission-denied", "Acesso negado.");

    const { pedidoId, acao, motivoRejeicao } = request.data;
    if (!pedidoId || !acao) throw new HttpsError("invalid-argument", "Dados insuficientes.");

    const pedidoRef  = db.ref(`InviteRequests/${pedidoId}`);
    const pedidoSnap = await pedidoRef.get();
    if (!pedidoSnap.exists()) throw new HttpsError("not-found", "Pedido não encontrado.");

    const pedido = pedidoSnap.val() as {
      uid: string; name: string; email: string; status: string;
    };
    if (pedido.status !== "pending")
      throw new HttpsError("failed-precondition", "Este pedido já foi processado.");

    const protocolo   = gerarProtocolo();
    const agora       = Date.now();
    const transporter = getTransporter();
    const emailUser   = process.env.EMAIL_USER ?? "";

    if (acao === "aprovar") {
      const codigoSnap = await db.ref("Invitation_code").get();
      const codigo     = codigoSnap.val() as string | null;
      if (!codigo) throw new HttpsError("not-found", "Código de convite não configurado.");

      const updates: Record<string, unknown> = {
        [`InviteRequests/${pedidoId}/status`]:      "approved",
        [`InviteRequests/${pedidoId}/resolved_at`]: agora,
        [`InviteRequests/${pedidoId}/resolved_by`]: request.auth.uid,
        [`InviteRequests/${pedidoId}/protocolo`]:   protocolo,
        [`InviteRequestsArquivo/${protocolo}`]: {
          ...pedido, status: "approved",
          resolved_at: agora, resolved_by: request.auth.uid, protocolo,
        },
      };
      await db.ref().update(updates);

      if (pedido.email) {
        await transporter.sendMail({
          from:    `"Tabu · Suporte" <${emailUser}>`,
          to:      pedido.email,
          subject: `[${protocolo}] Seu acesso ao Tabu foi aprovado — Bem-vindo!`,
          html:    emailConviteAprovado({ nome: pedido.name, codigo, protocolo, agora }),
        });
      }
      return { sucesso: true, protocolo, acao: "aprovado" };
    }

    if (acao === "rejeitar") {
      const motivo = motivoRejeicao?.trim() ?? "";
      const updates: Record<string, unknown> = {
        [`InviteRequests/${pedidoId}/status`]:          "rejected",
        [`InviteRequests/${pedidoId}/resolved_at`]:     agora,
        [`InviteRequests/${pedidoId}/resolved_by`]:     request.auth.uid,
        [`InviteRequests/${pedidoId}/motivo_rejeicao`]: motivo,
        [`InviteRequests/${pedidoId}/protocolo`]:       protocolo,
        [`InviteRequestsArquivo/${protocolo}`]: {
          ...pedido, status: "rejected",
          resolved_at: agora, resolved_by: request.auth.uid,
          motivo_rejeicao: motivo, protocolo,
        },
      };
      await db.ref().update(updates);

      if (pedido.email) {
        await transporter.sendMail({
          from:    `"Tabu · Suporte" <${emailUser}>`,
          to:      pedido.email,
          subject: `[${protocolo}] Resposta à sua solicitação de acesso — Tabu`,
          html:    emailConviteRecusado({ nome: pedido.name, motivo, protocolo, agora }),
        });
      }
      return { sucesso: true, protocolo, acao: "rejeitado" };
    }

    throw new HttpsError("invalid-argument", "Ação inválida.");
  }
);

// ══════════════════════════════════════════════════════════════════════════════
//  5. NOTIFICAR NOVO SEGUIDOR
// ══════════════════════════════════════════════════════════════════════════════
export const notificarNovoSeguidor = onValueCreated(
  { ref: "Followers/{followedUid}/{followerUid}", region: "us-central1" },
  async (event) => {
    const { followedUid, followerUid } = event.params;
    if (followedUid === followerUid) return null;

    const db           = getDatabase();
    const followerNome = await getNome(followerUid);
    const followerAvSnap = await db.ref(`Users/${followerUid}/avatar`).get();
    const followerAv     = followerAvSnap.val() as string | null;

    const snap = await db
      .ref(`Notifications/${followedUid}`)
      .orderByChild("type")
      .equalTo("follow")
      .limitToLast(1)
      .get();

    if (snap.exists()) {
      const [key, existing] = Object.entries(snap.val() as Record<string, NotifData>)[0];
      const ageHours = (Date.now() - existing.created_at) / 3_600_000;

      if (!existing.read && ageHours < 24) {
        const newCount     = (existing.count ?? 1) + 1;
        const newActorUids = [...(existing.actor_uids ?? []), followerUid];
        const updates: Record<string, unknown> = {
          [`Notifications/${followedUid}/${key}/count`]:      newCount,
          [`Notifications/${followedUid}/${key}/actor_uids`]: newActorUids,
        };

        if (newCount % FOLLOW_GROUP_SIZE === 0) {
          const body = `${newCount} pessoas começaram a seguir você`;
          updates[`Notifications/${followedUid}/${key}/body`]       = body;
          updates[`Notifications/${followedUid}/${key}/created_at`] = Date.now();
          await db.ref().update(updates);
          await updateNotifBadge(followedUid);
          await incrementDailyCount(followedUid, "follow");
          await sendFcmNotif({
            recipientUid: followedUid,
            title: "NOVOS SEGUIDORES", body,
            data: { type: "follow", actorUid: followerUid, targetId: "", targetType: "" },
          });
        } else {
          await db.ref().update(updates);
        }
        return null;
      }
    }

    if (!(await canSendNotification(followedUid, "follow"))) return null;

    const body  = `${followerNome} começou a seguir você`;
    const notif: NotifData = {
      recipient_uid: followedUid,
      type:          "follow",
      title:         "NOVO SEGUIDOR",
      body,
      actor_uid:     followerUid,
      actor_name:    followerNome,
      actor_avatar:  followerAv ?? undefined,
      created_at:    Date.now(),
      read:          false,
      count:         1,
      actor_uids:    [followerUid],
    };
    await writeAndNotify(followedUid, notif, body);
    await incrementDailyCount(followedUid, "follow");
    return null;
  }
);

// ══════════════════════════════════════════════════════════════════════════════
//  6. NOTIFICAR NOVA CURTIDA
// ══════════════════════════════════════════════════════════════════════════════
export const notificarNovaCurtida = onValueCreated(
  { ref: "PostLikes/{postId}/{likerUid}", region: "us-central1" },
  async (event) => {
    const { postId, likerUid } = event.params;
    const db = getDatabase();

    const postSnap = await db.ref(`Posts/post/${postId}`).get();
    if (!postSnap.exists()) return null;

    const post     = postSnap.val() as Record<string, unknown>;
    const ownerUid = (post.owner_id ?? post.post_owner_id ?? post.user_id) as string | undefined;
    if (!ownerUid || ownerUid === likerUid) return null;

    const likerNome   = await getNome(likerUid);
    const likerAvSnap = await db.ref(`Users/${likerUid}/avatar`).get();
    const likerAv     = likerAvSnap.val() as string | null;

    const snap = await db
      .ref(`Notifications/${ownerUid}`)
      .orderByChild("target_id")
      .equalTo(postId)
      .limitToLast(1)
      .get();

    if (snap.exists()) {
      const [key, existing] = Object.entries(snap.val() as Record<string, NotifData>)[0];
      const ageHours = (Date.now() - existing.created_at) / 3_600_000;

      if (existing.type === "like" && !existing.read && ageHours < 24) {
        const newCount     = (existing.count ?? 1) + 1;
        const newActorUids = [...(existing.actor_uids ?? []), likerUid];
        const updates: Record<string, unknown> = {
          [`Notifications/${ownerUid}/${key}/count`]:      newCount,
          [`Notifications/${ownerUid}/${key}/actor_uids`]: newActorUids,
        };

        if (newCount % LIKE_GROUP_SIZE === 0) {
          const body = `${newCount} pessoas curtiram sua publicação`;
          updates[`Notifications/${ownerUid}/${key}/body`]       = body;
          updates[`Notifications/${ownerUid}/${key}/created_at`] = Date.now();
          await db.ref().update(updates);
          await updateNotifBadge(ownerUid);
          await incrementDailyCount(ownerUid, "like");
          await sendFcmNotif({
            recipientUid: ownerUid,
            title: "NOVAS CURTIDAS", body,
            data: { type: "like", targetId: postId, targetType: "post", actorUid: likerUid },
          });
        } else {
          await db.ref().update(updates);
        }
        return null;
      }
    }

    if (!(await canSendNotification(ownerUid, "like"))) return null;

    const body  = `${likerNome} curtiu sua publicação`;
    const notif: NotifData = {
      recipient_uid: ownerUid,
      type:          "like",
      title:         "NOVA CURTIDA",
      body,
      actor_uid:     likerUid,
      actor_name:    likerNome,
      actor_avatar:  likerAv ?? undefined,
      target_id:     postId,
      target_type:   "post",
      created_at:    Date.now(),
      read:          false,
      count:         1,
      actor_uids:    [likerUid],
    };
    await writeAndNotify(ownerUid, notif, body);
    await incrementDailyCount(ownerUid, "like");
    return null;
  }
);

// ══════════════════════════════════════════════════════════════════════════════
//  7. NOTIFICAR NOVO COMENTÁRIO
// ══════════════════════════════════════════════════════════════════════════════
export const notificarNovoComentario = onValueCreated(
  { ref: "Comments/{postId}/{commentId}", region: "us-central1" },
  async (event) => {
    const { postId, commentId } = event.params;
    if (commentId === "_placeholder") return null;

    const comment = event.data.val() as {
      author_id?: string;
      user_id?:   string;
      text?:      string;
      content?:   string;
    } | null;
    if (!comment) return null;

    const commenterUid = comment.author_id ?? comment.user_id;
    const commentText  = comment.text ?? comment.content ?? "";
    if (!commenterUid || !commentText) return null;

    const db = getDatabase();
    const postSnap = await db.ref(`Posts/post/${postId}`).get();
    if (!postSnap.exists()) return null;

    const post     = postSnap.val() as Record<string, unknown>;
    const ownerUid = (post.owner_id ?? post.post_owner_id ?? post.user_id) as string | undefined;
    if (!ownerUid || ownerUid === commenterUid) return null;

    if (!(await canSendNotification(ownerUid, "comment"))) return null;

    const commenterNome   = await getNome(commenterUid);
    const commenterAvSnap = await db.ref(`Users/${commenterUid}/avatar`).get();
    const commenterAv     = commenterAvSnap.val() as string | null;

    const truncated = commentText.length > 50
      ? `${commentText.substring(0, 50)}...`
      : commentText;

    const body  = `${commenterNome} comentou: "${truncated}"`;
    const notif: NotifData = {
      recipient_uid: ownerUid,
      type:          "comment",
      title:         "NOVO COMENTÁRIO",
      body,
      actor_uid:     commenterUid,
      actor_name:    commenterNome,
      actor_avatar:  commenterAv ?? undefined,
      target_id:     postId,
      target_type:   "post",
      created_at:    Date.now(),
      read:          false,
      count:         1,
      actor_uids:    [commenterUid],
    };
    await writeAndNotify(ownerUid, notif, body);
    await incrementDailyCount(ownerUid, "comment");
    return null;
  }
);

// 

// ══════════════════════════════════════════════════════════════════════════════
//  9. NOTIFICAR NOVA SOLICITAÇÃO DE CHAT
// ══════════════════════════════════════════════════════════════════════════════
export const notificarSolicitacaoChat = onValueCreated(
  { ref: "ChatRequests/{requestId}", region: "us-central1" },
  async (event) => {
    const { requestId } = event.params;
    const request = event.data.val() as {
      from_uid?:    string;
      to_uid?:      string;
      from_name?:   string;
      from_avatar?: string;
      status?:      string;
    } | null;

    console.log(`[notificarSolicitacaoChat] Triggered for requestId=${requestId}`);

    if (!request) return null;
    if (request.status && request.status !== "pending") return null;

    const fromUid    = request.from_uid;
    const toUid      = request.to_uid;
    const fromName   = request.from_name   ?? "Alguém";
    const fromAvatar = request.from_avatar;

    if (!fromUid || !toUid) {
      console.error(`[notificarSolicitacaoChat] Missing UIDs — from_uid=${fromUid}, to_uid=${toUid}`);
      return null;
    }

    const db   = getDatabase();
    const body = `${fromName} quer conversar com você`;
    const now  = Date.now();

    const notif: NotifData = {
      recipient_uid: toUid,
      type:          "chat_request",
      title:         "NOVA SOLICITAÇÃO",
      body,
      actor_uid:     fromUid,
      actor_name:    fromName,
      actor_avatar:  fromAvatar,
      target_id:     requestId,
      target_type:   "chat_request",
      created_at:    now,
      read:          false,
      count:         1,
      actor_uids:    [fromUid],
    };

    const key = db.ref(`Notifications/${toUid}`).push().key!;
    await db.ref(`Notifications/${toUid}/${key}`).set({ ...notif, id: key });
    await updateNotifBadge(toUid);

    await sendFcmNotif({
      recipientUid: toUid,
      title:        "NOVA SOLICITAÇÃO",
      body,
      data: {
        type:       "chat_request",
        request_id: requestId,
        other_uid:  fromUid,
      },
    });

    return null;
  }
);

// ══════════════════════════════════════════════════════════════════════════════
//  10. NOTIFICAR SOLICITAÇÃO ACEITA
// ══════════════════════════════════════════════════════════════════════════════
export const notificarChatAceito = onValueWritten(
  { ref: "UserChatRequests/{uid}/{chatId}", region: "us-central1" },
  async (event) => {
    const { uid, chatId } = event.params;
    const before = event.data.before.val();
    const after  = event.data.after.val();

    if (before !== "pending" || after !== "accepted") return null;

    const db = getDatabase();

    const parts    = chatId.split("_").sort();
    const otherUid = parts[0] === uid ? parts[1] : parts[0];

    const acceptorSnap = await db.ref(`Users/${uid}`).get();
    if (!acceptorSnap.exists()) return null;

    const acceptorData   = acceptorSnap.val() as Record<string, unknown>;
    const acceptorName   = (acceptorData.name   as string)           ?? "Usuário";
    const acceptorAvatar = (acceptorData.avatar as string | undefined);

    const body = `${acceptorName} aceitou sua solicitação`;
    const now  = Date.now();

    const notif: NotifData = {
      recipient_uid: otherUid,
      type:          "chat_accepted",
      title:         "SOLICITAÇÃO ACEITA",
      body,
      actor_uid:     uid,
      actor_name:    acceptorName,
      actor_avatar:  acceptorAvatar,
      target_id:     chatId,
      target_type:   "chat",
      created_at:    now,
      read:          false,
      count:         1,
      actor_uids:    [uid],
    };

    const key = db.ref(`Notifications/${otherUid}`).push().key!;
    await db.ref(`Notifications/${otherUid}/${key}`).set({ ...notif, id: key });
    await updateNotifBadge(otherUid);

    await sendFcmNotif({
      recipientUid: otherUid,
      title:        "SOLICITAÇÃO ACEITA",
      body,
      data: {
        type:      "chat_accepted",
        chat_id:   chatId,
        other_uid: uid,
      },
    });

    return null;
  }
);

// ══════════════════════════════════════════════════════════════════════════════
//  11. NOTIFICAR NOVA MENSAGEM (com idempotency lock e agrupamento)
// ══════════════════════════════════════════════════════════════════════════════
export const notificarNovaMensagem = onValueCreated(
  { ref: "ChatMessages/{chatId}/{msgId}", region: "us-central1" },
  async (event) => {
    const { chatId, msgId } = event.params;

    if (msgId === "_placeholder") return null;

    const msg = event.data.val() as {
      text?:      string;
      sender_id?: string;
      senderId?:  string;
      read_by?:   Record<string, boolean>;
      timestamp?: number;
    } | null;

    if (!msg?.text) return null;

    const senderId = msg.senderId ?? msg.sender_id;
    if (!senderId) return null;

    const readBy      = msg.read_by ?? {};
    const recipientId = Object.keys(readBy).find((uid) => readBy[uid] === false);
    if (!recipientId) return null;

    const db = getDatabase();

    // ── IDEMPOTENCY LOCK ──────────────────────────────────────────────────
    const lockRef  = db.ref(`NotificationLocks/chat_msg/${msgId}`);
    const lockSnap = await lockRef.get();
    if (lockSnap.exists()) {
      console.log(`[notificarNovaMensagem] Lock já existe para msgId=${msgId}, abortando.`);
      return null;
    }
    await lockRef.set({ created_at: Date.now(), recipient: recipientId });
    // ──────────────────────────────────────────────────────────────────────

    console.log(`[notificarNovaMensagem] Nova mensagem de ${senderId} para ${recipientId} no chat ${chatId}`);

    const [tokenSnap, senderNameSnap, senderAvatarSnap] = await Promise.all([
      db.ref(`Users/${recipientId}/fcmToken`).get(),
      db.ref(`Users/${senderId}/name`).get(),
      db.ref(`Users/${senderId}/avatar`).get(),
    ]);

    const token        = tokenSnap.val() as string | null;
    const senderName   = (senderNameSnap.val() as string | null) ?? "Alguém";
    const senderAvatar = senderAvatarSnap.val() as string | null;
    const now          = msg.timestamp ?? Date.now();

    const truncatedText = msg.text.length > 100
      ? `${msg.text.substring(0, 100)}…`
      : msg.text;

    // ── AGRUPAMENTO ───────────────────────────────────────────────────────
    const existingSnap = await db
      .ref(`Notifications/${recipientId}`)
      .orderByChild("target_id")
      .equalTo(chatId)
      .limitToLast(1)
      .get();

    if (existingSnap.exists()) {
      const [key, existing] = Object.entries(
        existingSnap.val() as Record<string, NotifData>
      )[0];
      const ageMs = Date.now() - existing.created_at;

      if (existing.type === "chat_message" && !existing.read && ageMs < 120_000) {
        await db.ref(`Notifications/${recipientId}/${key}`).update({
          body:       truncatedText,
          count:      (existing.count ?? 1) + 1,
          created_at: now,
          actor_uids: [...(existing.actor_uids ?? []), senderId],
        });
        await updateNotifBadge(recipientId);
        console.log(`[notificarNovaMensagem] Notificação existente atualizada: ${key}`);

        if (token) {
          await sendChatFcm({
            token, recipientId, chatId, senderId,
            msgId, senderName, body: truncatedText,
          });
        }
        return null;
      }
    }
    // ──────────────────────────────────────────────────────────────────────

    const notif: NotifData = {
      recipient_uid: recipientId,
      type:          "chat_message",
      title:         senderName.toUpperCase(),
      body:          truncatedText,
      actor_uid:     senderId,
      actor_name:    senderName,
      actor_avatar:  senderAvatar ?? undefined,
      target_id:     chatId,
      target_type:   "chat",
      created_at:    now,
      read:          false,
      count:         1,
      actor_uids:    [senderId],
    };

    const key = db.ref(`Notifications/${recipientId}`).push().key!;
    await db.ref(`Notifications/${recipientId}/${key}`).set({ ...notif, id: key });
    await updateNotifBadge(recipientId);

    console.log(`[notificarNovaMensagem] Nova notificação criada: ${key}`);

    if (!token) return null;

    await sendChatFcm({
      token, recipientId, chatId, senderId,
      msgId, senderName, body: truncatedText,
    });

    return null;
  }
);