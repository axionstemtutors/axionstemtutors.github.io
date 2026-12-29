// When someone is logged in, show "My account" in the menu instead of "Sign up" and "Log in".
// It also removes "create an account" prompts (marked data-signed-out). This only changes what is shown. Each account page still checks the login with Supabase.
(function () {
  var loggedIn = false;
  try {
    loggedIn = Object.keys(localStorage).some(function (k) { return /^sb-.+-auth-token$/.test(k); });
  } catch (e) { return; }
  if (!loggedIn) return;
  document.querySelectorAll('[data-signed-out]').forEach(function (el) { el.remove(); });
  var login = document.querySelector('nav a[href="login.html"]');
  var signup = document.querySelector('nav a[href="signup.html"]');
  if (signup) signup.parentElement.remove();
  if (login) { login.href = 'account.html'; login.textContent = 'My account'; }
})();
