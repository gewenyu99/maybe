class SessionsController < ApplicationController
  before_action :set_session, only: :destroy
  skip_authentication only: %i[new create]

  layout "auth"

  def new
  end

  def create
    if user = User.authenticate_by(email: params[:email], password: params[:password])
      if user.otp_required?
        session[:mfa_user_id] = user.id
        redirect_to verify_mfa_path
      else
        @session = create_session_for(user)

        PostHog.identify(
          distinct_id: user.posthog_distinct_id,
          properties: user.posthog_properties
        )

        PostHog.capture(
          distinct_id: user.posthog_distinct_id,
          event: "user_logged_in",
          properties: {
            mfa_enabled: user.otp_required?,
            family_id: user.family_id,
            role: user.role
          }
        )

        redirect_to root_path
      end
    else
      flash.now[:alert] = t(".invalid_credentials")
      render :new, status: :unprocessable_entity
    end
  end

  def destroy
    PostHog.capture(
      distinct_id: Current.user.posthog_distinct_id,
      event: "user_logged_out",
      properties: {
        family_id: Current.user.family_id
      }
    )

    @session.destroy
    redirect_to new_session_path, notice: t(".logout_successful")
  end

  private
    def set_session
      @session = Current.user.sessions.find(params[:id])
    end
end
