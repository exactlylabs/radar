import {readFileSync} from "fs";
import {NextApiRequest, NextApiResponse} from "next";

interface IDiscordBody {
  embeds: any[];
}

interface IMailBody {
  name: string;
  email: string;
  company?: string;
  phoneNumber?: string;
  interests?: string[];
  otherInterest?: string;
}

enum MailReply {
  OK = 'Notification sent correctly',
  BAD_REQUEST = 'Missing body name and/or email',
  ERROR = 'Unexpected error'
}

// eslint-disable-next-line
export default async function (req: NextApiRequest, res: NextApiResponse) {
  try {
    res.setHeader('Access-Control-Allow-Origin', '*');
    const body: IMailBody = JSON.parse(req.body);
    if (!body || !body.name || !body.email)
      return res.status(400).json({msg: MailReply.BAD_REQUEST, status: 400});

    const errorSendingEmailNotification = await sendEmailNotification(body);
    const response = await sendDiscordNotification(body);
    const errorSendingDiscordNotification = response.status >= 400;

    if(errorSendingEmailNotification && errorSendingDiscordNotification)
      return res.status(500).json({msg: MailReply.ERROR, status: 500});

    return res.status(201).json({msg: MailReply.OK, status: 201});
  } catch (e) {
    console.error(e);
    return res.status(500).json({msg: MailReply.ERROR, status: 500});
  }
}

const getInterests = (interestArray?: string[], otherInterest?: string) => {
  if(!interestArray || interestArray.length === 0) return 'N/A';
  return `${interestArray.join(', ')}.${otherInterest ? ` Also added: ${otherInterest}` : ''}`;
}

const sendDiscordNotification = (body: IMailBody): Promise<any> => {
  if(!process.env.DISCORD_CONTACT_WEBHOOK_URL) return Promise.reject();
  const discordBody: IDiscordBody = {
    embeds: [
      {
        title: 'New Radar Contact Submission',
        color: 4946917,
        fields: [
          {
            name: 'Name',
            value: body.name
          },
          {
            name: 'Email',
            value: body.email,
            url: `mailto:${body.email}`
          },
          {
            name: 'Company',
            value: !!body.company ? body.company : 'N/A'
          },
          {
            name: 'Phone Number',
            value: !!body.phoneNumber ? body.phoneNumber : 'N/A'
          },
          {
            name: 'Interests',
            value: getInterests(body.interests)
          },
          {
            name: 'Other Interests',
            value: body.otherInterest ?? 'N/A',
          }
        ]
      }
    ]
  };
  return fetch(process.env.DISCORD_CONTACT_WEBHOOK_URL, {
    method: 'POST',
    headers: {'Content-Type': 'application/json'},
    body: JSON.stringify(discordBody)
  });
}

const sendEmailNotification = async (body: IMailBody) => {
  try {
    // Plain text, so nothing a visitor types is rendered as HTML.
    const text = [
      'New Radar Contact Submission:',
      '',
      `* Name: ${body.name}`,
      `* Email: ${body.email}`,
      ...(body.company ? [`* Company: ${body.company}`] : []),
      ...(body.phoneNumber ? [`* Phone Number: ${body.phoneNumber}`] : []),
      ...(body.interests ? [`* Interests: ${getInterests(body.interests, body.otherInterest)}`] : []),
    ].join('\n');
    const nodemailer = require('nodemailer');
    const transporter = nodemailer.createTransport({
      port: 465,
      host: "email-smtp.us-east-2.amazonaws.com",
      auth: {
        user: process.env.SMTP_USERNAME,
        pass: readFileSync('/run/secrets/SMTP_PASSWORD', 'utf8').trim(),
      },
      secure: true,
    });
    const mailData = {
      from: 'no-reply@radartoolkit.com',
      to: 'info@exactlylabs.com',
      subject: 'New Contact Submission',
      text,
      replyTo: body.email,
    }
    await transporter.sendMail(mailData);
    return false;
  } catch (e) {
    console.error(e);
    return true;
  }
}