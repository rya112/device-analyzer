// node --test testes/
const test = require('node:test'), assert = require('node:assert'), fs = require('fs'), path = require('path');
const html = fs.readFileSync(path.join(__dirname, '../comum/modelo.html'), 'utf8');
const m = {exports: {}};
new Function('module', html.match(/<script id="analise">([\s\S]*?)<\/script>/)[1])(m);
const {preparar, textoIA, limpar} = m.exports;
const AGORA = Date.parse('2026-12-31');
const android = (extra = '') => preparar({plataforma: 'android', versao: '0', geradoEm: 'x', bruto: fs.readFileSync(path.join(__dirname, 'android-exemplo.txt'), 'utf8') + extra}, AGORA);
const windows = fatos => preparar({plataforma: 'windows', versao: '0', geradoEm: 'x', fatos, secoes: []}, AGORA);
const nivel = (d, re) => (d.achados.find(a => re.test(a.titulo)) || {}).nivel;

test('android: lê a saída bruta', () => {
  const d = android();
  assert.equal(d.fatos.bateria.tempC, 31.2);
  assert.equal(d.fatos.volumes[0].livrePct, 8);
  assert.deepEqual(d.fatos.android.foraDaLoja, ['com.exemplo.lanterna']);
  assert.deepEqual(d.fatos.android.acessibilidade, ['com.exemplo.lanterna']);
  assert.equal(nivel(d, /^Pouco espaço/), 'critico');
  assert.equal(nivel(d, /^Patch de segurança de/), 'atencao');
  assert.equal(nivel(d, /^Bootloader bloqueado/), 'ok');
});
test('dados ausentes nunca viram "em ordem"', () => {
  for (const p of ['windows', 'linux', 'android']) {
    const d = preparar({plataforma: p, versao: '0', geradoEm: 'x', fatos: {}, bruto: ''}, AGORA);
    assert.ok(d.achados.length > 3);
    assert.deepEqual([...new Set(d.achados.map(a => a.nivel))], ['desconhecido'], p);
    assert.equal(d.resumo.nivel, 'desconhecido');
  }
});
test('windows: problemas geram sugestões, em ordem de gravidade', () => {
  const d = windows({sistema: {nome: 'Windows 10', semSuporte: true, pendentes: 3}, discos: {modelo: 'X', saudavel: false}, seguranca: {antivirus: true, firewall: false}, bateria: {presente: true, saudePct: 70}});
  assert.equal(nivel(d, /fora do suporte/), 'critico');
  assert.equal(nivel(d, /X indica falha/), 'critico');
  assert.equal(nivel(d, /Antivírus ativo/), 'ok');
  assert.equal(nivel(d, /Bateria com 70/), 'atencao');
  assert.equal(d.achados[0].nivel, 'critico');
  assert.match(d.achados[0].titulo, /X indica falha/);
  assert.match(d.resumo.titulo, /2 problemas críticos/);
  assert.ok(d.achados.filter(a => ['critico', 'atencao'].includes(a.nivel)).every(a => a.acao !== a.titulo));
});
test('texto para IA: remove dados pessoais e listas longas', () => {
  assert.equal(limpar('C:\\Users\\Maria\\a /home/maria/b a@b.com 00:11:22:33:44:55'), 'C:\\Users\\<usuario>\\a /home/<usuario>/b <email> <mac>');
  const d = android();
  assert.ok(!textoIA(d, false).includes('com.whatsapp'));
  assert.ok(textoIA(d, true).includes('com.whatsapp'));
});
