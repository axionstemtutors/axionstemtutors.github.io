-- Emails mention only the video-call tutorial; finish_tutorial is no longer used.
revoke execute on function public.finish_tutorial() from authenticated;
-- email_tutor_orientation and email_on_approval wording updated in place (see migration video_call_tutorial_emails).
