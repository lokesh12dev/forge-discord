'use strict';

// "Playing" presence for Forge Discord's own games in Activities (Shippy Container,
// the Flash games, .io Games). The client says which game is open; the name
// shown comes from the server's list, so nobody can put arbitrary text there.

module.exports = function register(socket, ctx) {
  const activity = () => ctx.state && ctx.state.activity;

  socket.on('set-game-activity', (data) => {
    if (!socket.user || !activity()) return;
    const game = data && typeof data.game === 'string' ? data.game : '';
    if (!game) {
      socket.forgeDiscordGame = null;
      // Another tab still playing keeps its game on show.
      for (const [, s] of ctx.io.of('/').sockets) {
        if (s.user && s.user.id === socket.user.id && s.forgeDiscordGame) return void activity().setForgeDiscordGame(socket.user.id, s.forgeDiscordGame);
      }
    }
    socket.forgeDiscordGame = activity().setForgeDiscordGame(socket.user.id, game) ? game : null;
  });

  // A tab that closes with a game open stops reporting it, unless another
  // of this person's tabs still has a game open.
  socket.on('disconnect', () => {
    if (!socket.forgeDiscordGame || !socket.user || !activity()) return;
    const uid = socket.user.id;
    for (const [, s] of ctx.io.of('/').sockets) {
      if (s !== socket && s.user && s.user.id === uid && s.forgeDiscordGame) return;
    }
    activity().setForgeDiscordGame(uid, '');
  });
};
